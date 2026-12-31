{ Filey - uToolDiscovery.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uToolDiscovery

   Finding the external tools Filey runs - ffprobe, mkvpropedit and
   mkvmerge - and proving each one starts. Moved out of TForm1 (uMain),
   which keeps one TToolAccess (FTools) for the session: where each tool
   is, and looking again if one has gone since it was found.

   A tool is looked for as a native Linux build on PATH first; failing
   that, the bundled Windows build is extracted from filey-src.zip (by the
   caller, through an AExtract callback: the zip handling lives in TForm1)
   and run directly on Windows or through Wine on Linux. Whatever is found
   is only trusted once it has actually run its version check.

   No form, no dialogs: everything here can be tested on its own (see
   tests/tcToolDiscovery.pas).
  ============================================================================== }

unit uToolDiscovery;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, uUtils, uRunEx;

type
  TExternalTool = (etFFProbe, etMKVPropEdit, etMKVMerge);

  TToolLocation = record
    // Full path of the tool, or '' if none was found that runs.
    Path: String;
    // 'wine ' for the bundled Windows build on Linux, otherwise ''. Kept
    // with its trailing space, as RunExCommand's callers always have.
    WinePrefix: String;
    // The bare file name that was found ('ffprobe' or 'ffprobe.exe').
    FileName: String;
  end;

  TToolLocations = array[TExternalTool] of TToolLocation;

  // Extracts the named files (bare names, e.g. 'ffprobe.exe') from
  // filey-src.zip into the config folder, if they aren't already current.
  TExtractToolsEvent = procedure(const ANames: array of String) of object;

const
  TOOL_LINUX_NAMES: array[TExternalTool] of String =
    ('ffprobe', 'mkvpropedit', 'mkvmerge');
  TOOL_WINDOWS_NAMES: array[TExternalTool] of String =
    ('ffprobe.exe', 'mkvpropedit.exe', 'mkvmerge.exe');
  // See uUtils.ToolRunsOK: ffprobe only exits cleanly for "-version".
  TOOL_VERSION_ARGS: array[TExternalTool] of String =
    ('-version', '--version', '--version');

// Where AName is: in AOpPath (Filey's config folder, where the bundled
// tools are extracted), then on PATH. '' if not found. Never the current
// folder: an ffprobe.exe left in whatever folder Filey was started from
// would otherwise be the one run.
function FindToolOnPath(const AOpPath, AName: String): String;

// The command that proves a tool starts: AExePath AVersionArg, through
// Wine if AWinePrefix isn't blank.
function ToolCheckCommand(
  const AWinePrefix, AExePath, AVersionArg: String): TRunExCommand;

// One tool, found and checked on its own (TToolAccess.Ensure's
// re-discovery). AIsLinux: running on Linux, so a native build is looked
// for first - and passed over if it won't run - and the bundled .exe needs
// Wine. AExtract may be nil (then
// only what is already on disk is found).
function DiscoverTool(const AOpPath: String; AIsLinux: Boolean;
  const ALinuxExeName, AWindowsExeName, AVersionArg: String;
  AExtract: TExtractToolsEvent): TToolLocation;

// All three tools, found together: the bundled ones that are needed are
// extracted in one go, and the three version checks - each of which can
// take seconds through Wine - run at the same time. Done on every launch.
// On Linux a native build that won't run is replaced by the bundled one,
// as a missing one is.
// ARejectedMKVMerge: an mkvmerge found beside mkvpropedit that would not
// run, for the caller to report ('' if none).
function DiscoverAllTools(const AOpPath: String; AIsLinux: Boolean;
  AExtract: TExtractToolsEvent; out ARejectedMKVMerge: String): TToolLocations;

type
  TExternalToolSet = set of TExternalTool;

  // Where the three tools are, for the session, looked for again if one
  // that was found has since gone.
  TToolAccess = class
  private
    FExtract: TExtractToolsEvent;
    FIsDiscovering: Boolean;
    FIsLinux: Boolean;
    FLocations: TToolLocations;
    FOpPath: String;
    function GetLocation(ATool: TExternalTool): TToolLocation;

  public
    constructor Create(const AOpPath: String; AIsLinux: Boolean;
      AExtract: TExtractToolsEvent);
    // ATool's command with AParams, through Wine where it needs it.
    function Command(ATool: TExternalTool;
      const AParams: array of String): TRunExCommand;
    // Looks for all three again. Pumps messages while the tools are
    // checked; a call made meanwhile does nothing and returns False.
    // ARejectedMKVMerge: see DiscoverAllTools.
    function DiscoverAll(out ARejectedMKVMerge: String): Boolean;
    // True once every one of ATools is there to run, looking again only if
    // one has gone. ffprobe is looked for on its own, the mkvtoolnix pair
    // only together (DiscoverAll), since either can be found by the other.
    function Ensure(ATools: TExternalToolSet;
      out ARejectedMKVMerge: String): Boolean;
    // The file is still there. Doesn't run it.
    function IsPresent(ATool: TExternalTool): Boolean;
    // 'ffprobe, mkvmerge', or '' if none is missing.
    function MissingNames: String;
    property Locations[ATool: TExternalTool]: TToolLocation read GetLocation;
      default;
  end;

implementation

uses
  uBaseUtils;

const
  WINE_PREFIX = 'wine ';

function DiscoverAllTools(const AOpPath: String; AIsLinux: Boolean;
  AExtract: TExtractToolsEvent; out ARejectedMKVMerge: String): TToolLocations;
var
  Bundled: TStringArray;
  BundledTool, CheckedTool, RetryTool: array of TExternalTool;
  Commands: TRunExCommandArray;
  ExitCodes: TIntegerArray;
  Outputs: TStringArray;
  i: Integer;
  t: TExternalTool;
  sDetectedDir, sFound, sMKVMergeExeName: String;
begin
  ARejectedMKVMerge := '';
  // mkvpropedit.exe / mkvmerge.exe (Windows builds) are PINNED to v64.0.0
  // "Willows" (2021-12-27), 32-bit - deliberately, not by neglect. This is
  // the last official mkvtoolnix release built against Qt5. Every build
  // from v64.0.0.45 onward moved to Qt6, whose minimum supported Windows
  // version is 10 - those builds call Windows-10+-only APIs unconditionally
  // (e.g. kernel32's SetThreadDescription) and fail to launch at all on
  // Windows 7/8.1 with "Entry Point Not Found... could not be located in
  // the dynamic link library". This isn't visible from mkvtoolnix's own
  // "officially supported OS" page, which only ever describes the CURRENT
  // policy, not when Windows 7/8.1 support was actually dropped - that
  // history lives only in the Qt5->Qt6 migration itself.
  // Do not update these two bundled binaries without re-verifying Windows
  // 7/8.1 compatibility first (i.e. confirming any replacement is still a
  // Qt5-era build), since a newer official release will silently break
  // launching on those two OSes even though it works fine on Windows 10/11.

  // Each tool is discovered the same, precise way as DiscoverTool: prefer
  // a native Linux build on PATH, otherwise fall back to the bundled
  // Windows build run through Wine - and the result is only trusted once
  // verified to both exist AND actually run. Here, though, the three
  // tools go through each step together, so the whole check takes about
  // as long as the slowest tool rather than the three added up.

  // 1. Native builds on PATH (Linux only).
  for t := Low(TExternalTool) to High(TExternalTool) do
  begin
    Result[t] := Default(TToolLocation);
    if AIsLinux then
    begin
      sFound := FindToolOnPath(AOpPath, TOOL_LINUX_NAMES[t]);
      if sFound <> EmptyStr then
      begin
        Result[t].FileName := TOOL_LINUX_NAMES[t];
        Result[t].Path := SafeExpandFileName(sFound);
      end;
    end;
  end;

  // 2. The bundled Windows build for every tool not found natively,
  // extracted from filey-src.zip together. As in DiscoverTool, the Wine
  // prefix and file name are set even if the .exe can't be found.
  Bundled := nil;
  BundledTool := nil;
  for t := Low(TExternalTool) to High(TExternalTool) do
    if Result[t].Path = EmptyStr then
    begin
      SetLength(Bundled, Length(Bundled) + 1);
      Bundled[High(Bundled)] := TOOL_WINDOWS_NAMES[t];
      SetLength(BundledTool, Length(BundledTool) + 1);
      BundledTool[High(BundledTool)] := t;
    end;
  if Length(Bundled) > 0 then
  begin
    if Assigned(AExtract) then AExtract(Bundled);
    for t in BundledTool do
    begin
      if AIsLinux then Result[t].WinePrefix := WINE_PREFIX;
      Result[t].FileName := TOOL_WINDOWS_NAMES[t];
      sFound := FindToolOnPath(AOpPath, TOOL_WINDOWS_NAMES[t]);
      if sFound <> EmptyStr then Result[t].Path := SafeExpandFileName(sFound);
    end;
  end;

  // 3. Every tool found is run once, all at the same time, to prove it
  // starts (ToolRunsOK's test: exit code 0). A file that has gone missing
  // since is discarded without running anything.
  Commands := nil;
  CheckedTool := nil;
  for t := Low(TExternalTool) to High(TExternalTool) do
  begin
    if (Result[t].Path = EmptyStr) or not FileExists(Result[t].Path) then
      Continue;
    SetLength(Commands, Length(Commands) + 1);
    Commands[High(Commands)] :=
      ToolCheckCommand(Result[t].WinePrefix, Result[t].Path,
      TOOL_VERSION_ARGS[t]);
    SetLength(CheckedTool, Length(CheckedTool) + 1);
    CheckedTool[High(CheckedTool)] := t;
  end;
  RunExBatchAndWait(Commands, [], Outputs, ExitCodes, Length(Commands));
  for t := Low(TExternalTool) to High(TExternalTool) do
    if (Result[t].Path <> EmptyStr) and not FileExists(Result[t].Path) then
    begin
      DebugLog(sb(['DiscoverAllTools: "', Result[t].FileName,
        '" resolved to "', Result[t].Path, '" but the file is missing - ',
        'discarding.']));
      Result[t] := Default(TToolLocation);
    end;
  RetryTool := nil;
  for i := 0 to High(CheckedTool) do if ExitCodes[i] <> 0 then
    begin
      t := CheckedTool[i];
      DebugLog(sb(['DiscoverAllTools: "', Result[t].FileName,
        '" resolved to "', Result[t].Path, '" but would not run (exit code ',
        ExitCodes[i], ') - discarding.']));
      // A native Linux build that won't run gets the bundled one instead,
      // as one that is missing does (step 2).
      if AIsLinux and (Result[t].WinePrefix = '') then
      begin
        SetLength(RetryTool, Length(RetryTool) + 1);
        RetryTool[High(RetryTool)] := t;
      end;
      Result[t] := Default(TToolLocation);
    end;

  // 4. Those broken native builds' bundled replacements: extracted, then
  // checked together through Wine, the same way as in steps 2 and 3.
  if Length(RetryTool) > 0 then
  begin
    Bundled := nil;
    for t in RetryTool do
    begin
      SetLength(Bundled, Length(Bundled) + 1);
      Bundled[High(Bundled)] := TOOL_WINDOWS_NAMES[t];
    end;
    if Assigned(AExtract) then AExtract(Bundled);
    Commands := nil;
    CheckedTool := nil;
    for t in RetryTool do
    begin
      Result[t].WinePrefix := WINE_PREFIX;
      Result[t].FileName := TOOL_WINDOWS_NAMES[t];
      sFound := FindToolOnPath(AOpPath, TOOL_WINDOWS_NAMES[t]);
      if sFound = EmptyStr then Continue;
      Result[t].Path := SafeExpandFileName(sFound);
      SetLength(Commands, Length(Commands) + 1);
      Commands[High(Commands)] :=
        ToolCheckCommand(WINE_PREFIX, Result[t].Path, TOOL_VERSION_ARGS[t]);
      SetLength(CheckedTool, Length(CheckedTool) + 1);
      CheckedTool[High(CheckedTool)] := t;
    end;
    if Length(Commands) > 0 then
    begin
      RunExBatchAndWait(Commands, [], Outputs, ExitCodes, Length(Commands));
      for i := 0 to High(CheckedTool) do if ExitCodes[i] <> 0 then
        begin
          t := CheckedTool[i];
          DebugLog(sb(['DiscoverAllTools: the bundled "',
            Result[t].FileName, '" would not run either (exit code ',
            ExitCodes[i], ').']));
          Result[t] := Default(TToolLocation);
        end;
    end;
  end;

  // Fallback: MKVToolNix always ships mkvmerge and mkvpropedit side by side.
  // If independent discovery above found mkvpropedit but somehow missed
  // mkvmerge, look for it right next to mkvpropedit - matching whichever
  // variant (native or the Wine-hosted .exe) mkvpropedit resolved to,
  // rather than guessing from the compile-time target OS.
  if (Result[etMKVMerge].Path = EmptyStr) and
    (Result[etMKVPropEdit].Path <> EmptyStr) then
  begin
    sDetectedDir := ExtractFilePath(Result[etMKVPropEdit].Path);
    sMKVMergeExeName := 'mkvmerge' + ExtractFileExt(
      Result[etMKVPropEdit].FileName);
    if FileExists(CombinePath(sDetectedDir, sMKVMergeExeName)) then
    begin
      Result[etMKVMerge].FileName := sMKVMergeExeName;
      // Inherits its sibling's Wine prefix.
      Result[etMKVMerge].WinePrefix := Result[etMKVPropEdit].WinePrefix;
      Result[etMKVMerge].Path := CombinePath(sDetectedDir, sMKVMergeExeName);
      if not ToolRunsOK(Result[etMKVMerge].WinePrefix,
        Result[etMKVMerge].Path, TOOL_VERSION_ARGS[etMKVMerge]) then
      begin
        ARejectedMKVMerge := Result[etMKVMerge].Path;
        Result[etMKVMerge] := Default(TToolLocation);
      end;
    end;
  end;
end;

function DiscoverTool(const AOpPath: String; AIsLinux: Boolean;
  const ALinuxExeName, AWindowsExeName, AVersionArg: String;
  AExtract: TExtractToolsEvent): TToolLocation;
var
  sFoundPath: String;
begin
  Result := Default(TToolLocation);

  // 1. Prefer a native Linux build already on PATH - no Wine needed - but
  // only one that runs. A broken one (a half-removed package, a missing
  // library) is passed over for the bundled build below, as a missing one
  // is: filey never installs anything into the system itself.
  if AIsLinux then
  begin
    sFoundPath := FindToolOnPath(AOpPath, ALinuxExeName);
    if sFoundPath <> EmptyStr then
    begin
      Result.FileName := ALinuxExeName;
      Result.Path := SafeExpandFileName(sFoundPath);
      if FileExists(Result.Path) and ToolRunsOK('', Result.Path,
        AVersionArg) then Exit;
      DebugLog(sb(['DiscoverTool: "', Result.Path, '" would not run - ',
        'trying the bundled ', AWindowsExeName, ' through Wine instead.']));
      Result := Default(TToolLocation);
    end;
  end;

  // 2. No native build that runs on this OS/PATH: fall back to the bundled
  // Windows build, extracting it from the app's zip resource if it is
  // missing or isn't this build's copy.

  // The Wine prefix is conditional on actually BEING on Linux, not on
  // "the native binary wasn't found". On Windows the bundled .exe IS the
  // native build. Prefixing it with 'wine ' there made step 3's
  // ToolRunsOK shell out to a "wine" that doesn't exist, which failed,
  // which discarded the tool - so a Windows build silently ended up with
  // FilePathFFProbe / FilePathMKVMerge / FilePathMKVPropEdit all empty
  // and every downstream IsBlank guard exiting early.
  if Result.Path = EmptyStr then
  begin
    if AIsLinux then Result.WinePrefix := WINE_PREFIX;
    Result.FileName := AWindowsExeName;
    if Assigned(AExtract) then AExtract([AWindowsExeName]);
    sFoundPath := FindToolOnPath(AOpPath, AWindowsExeName);
    if sFoundPath <> EmptyStr then
      Result.Path := SafeExpandFileName(sFoundPath);
  end;

  // 3. Precise verification of the bundled build: a resolved path is only
  // trusted once the file is confirmed to exist AND actually runs its
  // version check successfully - through Wine on Linux, exactly the way
  // the tool is actually invoked elsewhere in the app. This catches
  // stale/corrupt downloads and wrong-arch binaries that a bare FileExists
  // check would miss.
  if (Result.Path <> EmptyStr) and not (FileExists(Result.Path) and
    ToolRunsOK(Result.WinePrefix, Result.Path, AVersionArg)) then
  begin
    DebugLog(sb(['DiscoverTool: "', Result.FileName, '" resolved to "',
      Result.Path, '" but the file is missing or would not run - ',
      'discarding.']));
    Result := Default(TToolLocation);
  end;
end;

function FindToolOnPath(const AOpPath, AName: String): String;
begin
  Result := ExcludeTrailingPathDelimiter(
    FileSearch(AName, sb([AOpPath, PathSeparator,
    GetEnvironmentVariable('PATH')]), []));
end;

function ToolCheckCommand(
  const AWinePrefix, AExePath, AVersionArg: String): TRunExCommand;
begin
  Result := RunExCommand(AWinePrefix, AExePath, [AVersionArg]);
end;

constructor TToolAccess.Create(const AOpPath: String;
  AIsLinux: Boolean; AExtract: TExtractToolsEvent);
begin
  inherited Create;
  FOpPath := AOpPath;
  FIsLinux := AIsLinux;
  FExtract := AExtract;
end;

function TToolAccess.Command(ATool: TExternalTool;
  const AParams: array of String): TRunExCommand;
begin
  Result := RunExCommand(FLocations[ATool].WinePrefix,
    FLocations[ATool].Path, AParams);
end;

function TToolAccess.DiscoverAll(out ARejectedMKVMerge: String): Boolean;
var
  Found: TToolLocations;
begin
  ARejectedMKVMerge := '';
  // The checks pump messages, so a window activation (TForm1.AppActivate)
  // could otherwise start a second search inside the first.
  Result := not FIsDiscovering;
  if not Result then Exit;
  FIsDiscovering := True;
  try
    // By way of Found, so whatever runs meanwhile sees the old locations,
    // never half of the new ones.
    Found := DiscoverAllTools(FOpPath, FIsLinux, FExtract,
      ARejectedMKVMerge);
    FLocations := Found;
  finally
    FIsDiscovering := False;
  end;
end;

// The paths found at startup aren't trusted for the rest of the session: a
// bundled .exe can be deleted, moved or replaced since. Cheap in the common
// case: one FileExists per tool, and a process is only started once that fails.
function TToolAccess.Ensure(ATools: TExternalToolSet;
  out ARejectedMKVMerge: String): Boolean;
var
  Found: TToolLocation;

  function AllPresent: Boolean;
  var
    t: TExternalTool;
  begin
    for t in ATools do if not IsPresent(t) then Exit(False);
    Result := True;
  end;

begin
  ARejectedMKVMerge := '';
  Result := AllPresent;
  if Result then Exit;
  DebugLog('TToolAccess.Ensure: a tool has gone, looking again');
  if ATools = [etFFProbe] then
  begin
    Found := DiscoverTool(FOpPath, FIsLinux, TOOL_LINUX_NAMES[etFFProbe],
      TOOL_WINDOWS_NAMES[etFFProbe], TOOL_VERSION_ARGS[etFFProbe], FExtract);
    FLocations[etFFProbe] := Found;
  end
  else
    DiscoverAll(ARejectedMKVMerge);
  Result := AllPresent;
  if not Result then LogError('TToolAccess.Ensure: still missing: ' +
      MissingNames);
end;

function TToolAccess.GetLocation(ATool: TExternalTool): TToolLocation;
begin
  Result := FLocations[ATool];
end;

function TToolAccess.IsPresent(ATool: TExternalTool): Boolean;
begin
  Result := (FLocations[ATool].Path <> '') and
    FileExists(FLocations[ATool].Path);
end;

function TToolAccess.MissingNames: String;
const
  // The order the status bar has always listed them in.
  REPORT_ORDER: array[0..2] of TExternalTool =
    (etFFProbe, etMKVMerge, etMKVPropEdit);
var
  t: TExternalTool;
begin
  Result := '';
  for t in REPORT_ORDER do if not IsPresent(t) then
    begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + TOOL_LINUX_NAMES[t];
    end;
end;

end.
