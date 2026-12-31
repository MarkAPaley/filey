{ Filey - tcAboutReport.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcAboutReport;

{ The rows of About > Info that take some working out (uAboutReport): a
  file that may be missing, an external tool and its version (a small
  shell script standing in for ffprobe), what a missing tool's row
  suggests, the Wine launchers and allshows.txt. }

{$mode objfpc}{$H+}

interface

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF}
  Classes, SysUtils, fpcunit, testregistry, uAboutReport, uOSDetector,
  uStrings;

type
  TAboutReportTests = class(TTestCase)
  private
    FDir: String;
    FReport: TAboutReport;
    function MakeFile(const AName: String; const ALines: array of String): String;
    procedure CheckRow(AIndex: Integer; const AName, AValue: String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure RowsInOrder;
    procedure FileFound;
    procedure FileNotFoundNamed;
    procedure MissingToolOnLinuxSaysHowToInstall;
    procedure MissingToolUnknownDistro;
    procedure MissingToolOnWindows;
    {$IFDEF UNIX}
    procedure ToolVersionFirstDashField;
    {$ENDIF}
    procedure VersionOnlyEndsAtNumber;
    procedure VersionOnlyCutsSuffix;
    procedure VersionOnlyGitBuild;
    procedure VersionOnlyLeavesOtherLines;
    procedure WineLaunchersNotTried;
    procedure WineLauncherRows;
    procedure AllShowsThere;
    procedure AllShowsNotNeeded;
    procedure AllShowsMissingOnline;
    procedure AllShowsMissingOffline;
    procedure OpenSSLRow;
  end;

implementation

function TAboutReportTests.MakeFile(const AName: String;
  const ALines: array of String): String;
var
  SL: TStringList;
  s: String;
begin
  Result := IncludeTrailingPathDelimiter(FDir) + AName;
  SL := TStringList.Create;
  try
    for s in ALines do SL.Add(s);
    SL.SaveToFile(Result);
  finally
    SL.Free;
  end;
end;

procedure TAboutReportTests.CheckRow(AIndex: Integer;
  const AName, AValue: String);
begin
  AssertTrue('row ' + IntToStr(AIndex) + ' exists',
    AIndex <= High(FReport.Rows));
  AssertEquals('row ' + IntToStr(AIndex) + ' name', AName,
    FReport.Rows[AIndex].Name);
  AssertEquals('row ' + IntToStr(AIndex) + ' value', AValue,
    FReport.Rows[AIndex].Value);
end;

procedure TAboutReportTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-about-' + IntToStr(GetProcessID) + '-' +
    IntToStr(GetTickCount64);
  ForceDirectories(FDir);
  FReport := TAboutReport.Create(True, lpfApt);
end;

procedure TAboutReportTests.TearDown;
var
  SR: TSearchRec;
begin
  FreeAndNil(FReport);
  if FindFirst(IncludeTrailingPathDelimiter(FDir) + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Attr and faDirectory) = 0 then
        DeleteFile(IncludeTrailingPathDelimiter(FDir) + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  RemoveDir(FDir);
end;

procedure TAboutReportTests.RowsInOrder;
begin
  FReport.Add('a', '1');
  FReport.Add('b', '2');
  AssertEquals(2, Length(FReport.Rows));
  CheckRow(0, 'a', '1');
  CheckRow(1, 'b', '2');
end;

procedure TAboutReportTests.FileFound;
var
  sFile: String;
begin
  sFile := MakeFile('libssl-3-x64.dll', ['x']);
  FReport.AddFileRow(sFile, 'unused');
  CheckRow(0, 'libssl-3-x64.dll' + rsAboutExists, sFile);
end;

procedure TAboutReportTests.FileNotFoundNamed;
begin
  FReport.AddFileRow('', 'libcrypto-3-x64.dll');
  CheckRow(0, 'libcrypto-3-x64.dll' + rsAboutNotFound, rsAboutNoPath);
end;

procedure TAboutReportTests.MissingToolOnLinuxSaysHowToInstall;
begin
  FReport.AddToolRow('ffprobe', '', '', '-version', instFFprobe, True);
  AssertEquals('ffprobe' + rsAboutNotFound, FReport.Rows[0].Name);
  AssertTrue('the command for this distro: ' + FReport.Rows[0].Value,
    Pos('sudo apt install ffmpeg', FReport.Rows[0].Value) > 0);
  AssertTrue('with the tip', Pos(rsAboutInstallTip, FReport.Rows[0].Value) > 0);
end;

procedure TAboutReportTests.MissingToolUnknownDistro;
var
  R: TAboutReport;
begin
  R := TAboutReport.Create(True, lpfUnknown);
  try
    R.AddToolRow('mkvmerge', '', '', '--version', instMKVToolNix, False);
    AssertEquals('names the package, no command, no tip',
      Format(rsInstallPackageHint, ['mkvtoolnix']), R.Rows[0].Value);
  finally
    R.Free;
  end;
end;

procedure TAboutReportTests.MissingToolOnWindows;
var
  R: TAboutReport;
begin
  R := TAboutReport.Create(False, lpfUnknown);
  try
    R.AddToolRow('mkvpropedit', '', '', '--version', instMKVToolNix, False);
    AssertEquals(rsAboutBundledToolMissing, R.Rows[0].Value);
  finally
    R.Free;
  end;
end;

{$IFDEF UNIX}
procedure TAboutReportTests.ToolVersionFirstDashField;
var
  sTool: String;
begin
  sTool := MakeFile('zzfakeprobe', ['#!/bin/sh',
    'echo "ffprobe version 6.1.1-3ubuntu5 Copyright (c) 2007-2023"',
    'echo "built with gcc 13"']);
  FpChmod(sTool, &755);
  FReport.AddToolRow('ffprobe', sTool, '', '-version', instFFprobe, True);
  CheckRow(0, 'zzfakeprobe' + rsAboutExists, 'ffprobe version 6.1.1');
end;
{$ENDIF}

procedure TAboutReportTests.VersionOnlyEndsAtNumber;
begin
  // A dash in the copyright years used to cut it at "... (c) 2007".
  AssertEquals('ffprobe version 9.1', ToolVersionOnly(
    'ffprobe version 9.1 Copyright (c) 2007-2026 the FFmpeg developers'));
end;

procedure TAboutReportTests.VersionOnlyCutsSuffix;
begin
  AssertEquals('ffprobe version 4.4.2', ToolVersionOnly(
    'ffprobe version 4.4.2-0ubuntu0.22.04.1 Copyright (c) 2007-2021 the FFmpeg developers'));
end;

procedure TAboutReportTests.VersionOnlyGitBuild;
begin
  AssertEquals('ffprobe version n7.1.6', ToolVersionOnly(
    'ffprobe version n7.1.6-20261202 Copyright (c) 2007-2026'));
end;

procedure TAboutReportTests.VersionOnlyLeavesOtherLines;
begin
  AssertEquals('no "version"', 'something else entirely',
    ToolVersionOnly('something else entirely'));
  AssertEquals('"version" but no number', 'unknown version string',
    ToolVersionOnly('unknown version string'));
  AssertEquals('', ToolVersionOnly(''));
end;

procedure TAboutReportTests.WineLaunchersNotTried;
begin
  FReport.AddWineLauncherRows(nil);
  CheckRow(0, rsAboutWineLaunchers, rsAboutWineNotTried);
end;

procedure TAboutReportTests.WineLauncherRows;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.Add('Desktop shortcut=made');
    SL.Add('Menu entry=already there');
    FReport.AddWineLauncherRows(SL);
  finally
    SL.Free;
  end;
  CheckRow(0, 'Desktop shortcut', 'made');
  CheckRow(1, 'Menu entry', 'already there');
end;

procedure TAboutReportTests.AllShowsThere;
var
  sFile: String;
begin
  sFile := MakeFile('allshows.txt', ['x']);
  FReport.AddAllShowsRow(sFile, 'allshows.txt', False, False);
  CheckRow(0, 'allshows.txt' + rsAboutExists, sFile);
end;

procedure TAboutReportTests.AllShowsNotNeeded;
begin
  FReport.AddAllShowsRow(FDir + '/nothere.txt', 'allshows.txt', True, False);
  CheckRow(0, 'allshows.txt' + rsAboutNotNeeded,
    Format(rsAllShowsNotNeeded, [rsAboutZapAction]));
end;

procedure TAboutReportTests.AllShowsMissingOnline;
begin
  FReport.AddAllShowsRow(FDir + '/nothere.txt', 'allshows.txt', False, True);
  CheckRow(0, 'allshows.txt' + rsAboutNotFound,
    Format(rsAllShowsEmptyOnline, [rsAboutZapAction]));
end;

procedure TAboutReportTests.AllShowsMissingOffline;
begin
  FReport.AddAllShowsRow(FDir + '/nothere.txt', 'allshows.txt', False, False);
  CheckRow(0, 'allshows.txt' + rsAboutNotFound, rsAllShowsEmptyOffline);
end;

procedure TAboutReportTests.OpenSSLRow;
begin
  FReport.AddOpenSSLRow;
  AssertEquals(1, Length(FReport.Rows));
  AssertEquals('OpenSSL', FReport.Rows[0].Name);
  AssertTrue('says something', FReport.Rows[0].Value <> '');
end;

initialization
  RegisterTest(TAboutReportTests);

end.
