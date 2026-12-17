{ Filey - uAboutReport.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uAboutReport

   The rows of About > Info, worked out apart from the window: a list of
   name/value pairs (TAboutReport) and the rows that take some working out
   - a file that may be missing, an external tool and its version, the
   OpenSSL library, the Wine launchers, allshows.txt. Moved out of TForm1
   (uMain), whose BuildAboutReport adds the rows that need its tables and
   settings, then writes the lot into ABOUT.DBF.

   No form, no tables: tested on its own in tests/tcAboutReport.pas.
  ============================================================================== }

unit uAboutReport;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uOSDetector;

type
  TAboutRow = record
    Name, Value: String;
  end;
  TAboutRows = array of TAboutRow;

  TAboutReport = class
  private
    FIsLinux: Boolean;
    FPkgFamily: TLinuxPkgFamily;
    FRows: TAboutRows;

  public
    // AIsLinux and APkgFamily decide what a missing tool's row suggests:
    // on Linux the exact install command for this distro, since filey
    // ships only the Windows builds of its tools.
    constructor Create(AIsLinux: Boolean; APkgFamily: TLinuxPkgFamily);
    procedure Add(const AName, AValue: String);
    // allshows.txt (AFileName, shown as AName) is only needed to fill an
    // empty SHOWS.DBF, so its absence is usually fine: the row says which
    // case this is rather than a bare "[NOT FOUND]".
    procedure AddAllShowsRow(const AFileName, AName: String;
      AShowsHasRows, AIsInternetConnected: Boolean);
    // A file's row: its name, marked found or not found, and its path. AName
    // names the row when AFileName is '' (nothing was found, so there is no
    // file name to show) - otherwise the row was just " [NOT FOUND]".
    procedure AddFileRow(const AFileName: String; const AName: String = '');
    // The OpenSSL library filey's HTTPS downloads use, as loaded right now.
    procedure AddOpenSSLRow;
    // One external tool: its file name and the first line its version
    // argument prints, or - when APath is '' - how to get it. A bundled
    // Windows .exe on Linux runs through Wine (AWinePrefix <> '').
    // AVersionOnly ends that line at the version number (ToolVersionOnly),
    // for ffprobe, whose line goes on with a copyright notice.
    procedure AddToolRow(const AToolName, APath, AWinePrefix,
      AVersionArg: String; AWhat: TInstallable; AVersionOnly: Boolean);
    // What uDesktopIntegration's Wine launchers did this run: one row per
    // launcher, AStatus holding name=value lines.
    procedure AddWineLauncherRows(AStatus: TStrings);
    function InstallHintWithTip(AWhat: TInstallable): String;
    property Rows: TAboutRows read FRows;
  end;

// A tool's version line ended at its version number, and the number at its
// first '-' (a distribution's or builder's suffix):
//   "ffprobe version 9.1 Copyright (c) 2007-2026 the FFmpeg developers"
//     -> "ffprobe version 9.1"
//   "ffprobe version 6.1.1-3ubuntu5 Copyright (c) 2007-2023 ..."
//     -> "ffprobe version 6.1.1"
// A line without "version " followed by a number comes back unchanged.
function ToolVersionOnly(const ALine: String): String;

implementation

uses
  StrUtils, openssl, uBaseUtils, uManagedUtils, uStrings, uUtils, uRunEx;

constructor TAboutReport.Create(AIsLinux: Boolean;
  APkgFamily: TLinuxPkgFamily);
begin
  inherited Create;
  FIsLinux := AIsLinux;
  FPkgFamily := APkgFamily;
end;

procedure TAboutReport.Add(const AName, AValue: String);
begin
  SetLength(FRows, Length(FRows) + 1);
  FRows[High(FRows)].Name := AName;
  FRows[High(FRows)].Value := AValue;
end;

procedure TAboutReport.AddAllShowsRow(const AFileName, AName: String;
  AShowsHasRows, AIsInternetConnected: Boolean);
begin
  if FileExists(AFileName) then
    Add(AName + rsAboutExists, AFileName)
  else if AShowsHasRows then
    Add(AName + rsAboutNotNeeded,
      Format(rsAllShowsNotNeeded, [rsAboutZapAction]))
  else if AIsInternetConnected then
    Add(AName + rsAboutNotFound,
      Format(rsAllShowsEmptyOnline, [rsAboutZapAction]))
  else
    Add(AName + rsAboutNotFound, rsAllShowsEmptyOffline);
end;

procedure TAboutReport.AddFileRow(const AFileName: String; const AName: String);
var
  sName: String;
begin
  sName := efn(AFileName);
  if sName = '' then sName := AName;
  Add(sName + IfExists(AFileName, rsAboutExists, rsAboutNotFound),
    StrUtils.IfThen(AFileName <> '', AFileName, rsAboutNoPath));
end;

procedure TAboutReport.AddOpenSSLRow;
var
  s: String;
begin
  s := '';
  try
    {$IFDEF WINDOWS}
    // Not loaded here just to show it: on Windows, InitSSLInterface seeds
    // its random generator from a full screenshot (see the note in
    // uManagedUtils' initialization section). It loads by itself on the
    // first download.
    if not IsSSLloaded then
    begin
      Add('OpenSSL', rsOpenSSLNotLoadedYet);
      Exit;
    end;
    {$ENDIF}
    // OpenSSL 1.1 and 3.x. Loads the library first if it isn't yet.
    s := OpenSSLGetVersion(0);
    {$PUSH}{$WARN SYMBOL_DEPRECATED OFF}
    // OpenSSL 1.0.x (libeay32/ssleay32 - bundled for Windows before
    // 3.5.0.0, and still loaded if the OpenSSL 3 DLLs are missing) has no
    // OpenSSL_version function, only SSLeay_version.
    if (s = '') and IsSSLloaded then s := SSLeayversion(0);
    {$POP}
  except
    on E: Exception do
      LogError('About report: OpenSSL version check failed', E);
  end;
  if s = '' then
  begin
    if IsSSLloaded then s := rsOpenSSLLoadedNoVersion
    else if FIsLinux then
      s := Format(rsOpenSSLNotLoadedHint, [InstallHintWithTip(instOpenSSL)])
    else
      s := rsOpenSSLNotLoaded;
  end;
  Add('OpenSSL', s);
end;

procedure TAboutReport.AddWineLauncherRows(AStatus: TStrings);
var
  i: Integer;
begin
  if (AStatus = nil) or (AStatus.Count = 0) then
  begin
    Add(rsAboutWineLaunchers, rsAboutWineNotTried);
    Exit;
  end;
  for i := 0 to AStatus.Count - 1 do
    Add(AStatus.Names[i], AStatus.ValueFromIndex[i]);
end;

function TAboutReport.InstallHintWithTip(AWhat: TInstallable): String;
begin
  Result := InstallHint(FPkgFamily, AWhat);
  // Follows an "Install with: ..." hint. ExtractInstallCommand stops at
  // the two spaces and '(' this starts with, so they stay out of the
  // translatable text.
  if InstallCommand(FPkgFamily, AWhat) <> '' then
    Result := Result + '  (' + rsAboutInstallTip + ')';
end;

// First line the tool prints for AVersionArg, ended at its version number
// if AVersionOnly. A bundled Windows .exe on Linux runs through Wine, the
// same way filey runs it everywhere else; launching the .exe directly just
// fails.
function ToolVersion(const APath, AWinePrefix, AVersionArg: String;
  AVersionOnly: Boolean): String;
var
  iExit: Integer;
  SL: TSmartStrings;
begin
  if Trim(AWinePrefix) = '' then
  begin
    Result := GetToolVer(APath, AVersionArg);
    if AVersionOnly and (Result <> rsNoVersionFound) then
      Result := ToolVersionOnly(Result);
    Exit;
  end;
  Result := rsNoVersionFound;
  SL.Value.Text := Trim(RunEx('wine', [APath, AVersionArg], iExit));
  if (iExit <> -1) and (SL.Value.Count > 0) then
    if AVersionOnly then
      Result := Format(rsAboutViaWine, [ToolVersionOnly(SL.Value[0])])
    else
      Result := Format(rsAboutViaWine, [SL.Value[0]]);
end;

function ToolVersionOnly(const ALine: String): String;
const
  cVersion = 'version ';
var
  iStart, iEnd: Integer;
begin
  Result := ALine;
  iStart := Pos(cVersion, ALine);
  if iStart = 0 then Exit;
  iStart := iStart + Length(cVersion);
  iEnd := iStart;
  // The number may start with a letter: git builds say "version n7.1.6-...".
  while (iEnd <= Length(ALine)) and not (ALine[iEnd] in [' ', '-']) do
    Inc(iEnd);
  if (iEnd = iStart) or
    not ((ALine[iStart] in ['0'..'9']) or ((iEnd - iStart > 1) and
    (ALine[iStart + 1] in ['0'..'9']))) then Exit;
  Result := Copy(ALine, 1, iEnd - 1);
end;

procedure TAboutReport.AddToolRow(const AToolName, APath, AWinePrefix,
  AVersionArg: String; AWhat: TInstallable; AVersionOnly: Boolean);
var
  sVer: String;
begin
  if APath = '' then
  begin
    if FIsLinux then
      Add(AToolName + rsAboutNotFound, InstallHintWithTip(AWhat))
    else
      Add(AToolName + rsAboutNotFound, rsAboutBundledToolMissing);
    Exit;
  end;
  sVer := ToolVersion(APath, AWinePrefix, AVersionArg, AVersionOnly);
  Add(efn(APath) + IfExists(APath, rsAboutExists, rsAboutNotFound), sVer);
end;

end.
