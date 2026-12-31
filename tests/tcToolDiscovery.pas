{ Filey - tcToolDiscovery.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcToolDiscovery;

{ Finding and checking the external tools (uToolDiscovery), with small
  shell scripts standing in for ffprobe and the mkvtoolnix programs. Unix
  only: the stand-ins are shell scripts. }

{$mode objfpc}{$H+}

interface

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF}
  Classes, SysUtils, fpcunit, testregistry, uToolDiscovery;

{$IFDEF UNIX}
type
  TToolDiscoveryTests = class(TTestCase)
  private
    FDir: String;
    FAccess: TToolAccess;
    FNested: Boolean;
    FExtracted: TStringList;
    // A stand-in tool: exits AExitCode, whatever it's asked.
    procedure MakeTool(const AName: String; AExitCode: Integer);
    procedure NestedExtract(const ANames: array of String);
    procedure RecordExtract(const ANames: array of String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure FindsToolInConfigFolder;
    procedure FindsToolOnPath;
    procedure IgnoresCurrentFolder;
    procedure NativeToolThatRuns;
    procedure BrokenNativeToolFallsBackToBundled;
    procedure BrokenNativeToolsFallBackTogether;
    procedure WindowsBuildNeedsNoWine;
    procedure AllToolsTogether;
    procedure AccessFindsAToolThatHasGone;
    procedure AccessReportsWhatIsMissing;
    procedure AccessWindowsNeedsNoWine;
    procedure AccessRefusesNestedDiscovery;
  end;
{$ENDIF}

implementation

{$IFDEF UNIX}
procedure TToolDiscoveryTests.MakeTool(const AName: String;
  AExitCode: Integer);
var
  SL: TStringList;
  sFile: String;
begin
  sFile := IncludeTrailingPathDelimiter(FDir) + AName;
  SL := TStringList.Create;
  try
    SL.Add('#!/bin/sh');
    SL.Add('exit ' + IntToStr(AExitCode));
    SL.SaveToFile(sFile);
  finally
    SL.Free;
  end;
  FpChmod(sFile, &755);
end;

procedure TToolDiscoveryTests.RecordExtract(const ANames: array of String);
var
  s: String;
begin
  for s in ANames do FExtracted.Add(s);
end;

procedure TToolDiscoveryTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-tools-' + IntToStr(GetProcessID) + '-' +
    IntToStr(GetTickCount64);
  ForceDirectories(FDir);
  FExtracted := TStringList.Create;
end;

procedure TToolDiscoveryTests.TearDown;
var
  SR: TSearchRec;
begin
  FreeAndNil(FExtracted);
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

procedure TToolDiscoveryTests.NestedExtract(const ANames: array of String);
var
  s: String;
begin
  RecordExtract(ANames);
  FNested := FAccess.DiscoverAll(s);
end;

procedure TToolDiscoveryTests.AccessFindsAToolThatHasGone;
var
  s: String;
begin
  MakeTool('ffprobe', 0);
  MakeTool('mkvmerge', 0);
  MakeTool('mkvpropedit', 0);
  FAccess := TToolAccess.Create(FDir, True, @RecordExtract);
  try
    AssertTrue(FAccess.DiscoverAll(s));
    AssertEquals('', FAccess.MissingNames);
    DeleteFile(IncludeTrailingPathDelimiter(FDir) + 'mkvmerge');
    AssertFalse('gone', FAccess.IsPresent(etMKVMerge));
    MakeTool('mkvmerge', 0);
    AssertTrue(FAccess.Ensure([etMKVMerge, etMKVPropEdit], s));
    AssertEquals('nothing extracted', 0, FExtracted.Count);
  finally
    FreeAndNil(FAccess);
  end;
end;

procedure TToolDiscoveryTests.AccessReportsWhatIsMissing;
begin
  FAccess := TToolAccess.Create(FDir, True, nil);
  try
    AssertEquals('ffprobe, mkvmerge, mkvpropedit', FAccess.MissingNames);
  finally
    FreeAndNil(FAccess);
  end;
end;

procedure TToolDiscoveryTests.AccessWindowsNeedsNoWine;
var
  s: String;
begin
  MakeTool('ffprobe.exe', 0);
  MakeTool('mkvmerge.exe', 0);
  MakeTool('mkvpropedit.exe', 0);
  FAccess := TToolAccess.Create(FDir, False, @RecordExtract);
  try
    AssertTrue(FAccess.DiscoverAll(s));
    AssertEquals('', FAccess[etFFProbe].WinePrefix);
    AssertEquals('', FAccess.MissingNames);
  finally
    FreeAndNil(FAccess);
  end;
end;

procedure TToolDiscoveryTests.AccessRefusesNestedDiscovery;
var
  s: String;
begin
  FNested := True;
  FAccess := TToolAccess.Create(FDir, False, @NestedExtract);
  try
    AssertTrue('outer', FAccess.DiscoverAll(s));
    AssertEquals('extract asked once', 3, FExtracted.Count);
    AssertFalse('inner refused', FNested);
  finally
    FreeAndNil(FAccess);
  end;
end;

procedure TToolDiscoveryTests.FindsToolInConfigFolder;
begin
  MakeTool('zzfakeprobe', 0);
  AssertEquals(IncludeTrailingPathDelimiter(FDir) + 'zzfakeprobe',
    FindToolOnPath(FDir, 'zzfakeprobe'));
end;

procedure TToolDiscoveryTests.FindsToolOnPath;
begin
  AssertTrue('sh on PATH', FindToolOnPath(FDir, 'sh') <> '');
end;

procedure TToolDiscoveryTests.IgnoresCurrentFolder;
var
  sOldDir: String;
begin
  MakeTool('zzonlyhere', 0);
  sOldDir := GetCurrentDir;
  try
    SetCurrentDir(FDir);
    // Not in the config folder given, not on PATH: only in the current
    // folder, which must not count.
    AssertEquals('', FindToolOnPath('/nonexistent-filey-dir', 'zzonlyhere'));
  finally
    SetCurrentDir(sOldDir);
  end;
end;

procedure TToolDiscoveryTests.NativeToolThatRuns;
var
  T: TToolLocation;
begin
  MakeTool('zzfakeprobe', 0);
  T := DiscoverTool(FDir, True, 'zzfakeprobe', 'zzfakeprobe.exe', '-version',
    @RecordExtract);
  AssertEquals('path', IncludeTrailingPathDelimiter(FDir) + 'zzfakeprobe',
    T.Path);
  AssertEquals('file name', 'zzfakeprobe', T.FileName);
  AssertEquals('no Wine for a native build', '', T.WinePrefix);
  AssertEquals('nothing extracted', 0, FExtracted.Count);
end;

procedure TToolDiscoveryTests.BrokenNativeToolFallsBackToBundled;
var
  T: TToolLocation;
begin
  // A native build that won't run is passed over for the bundled .exe,
  // the same as a missing one. (No .exe here, so nothing runs through Wine:
  // the test only sees that it was asked for, and the native one dropped.)
  MakeTool('zzbrokenprobe', 1);
  T := DiscoverTool(FDir, True, 'zzbrokenprobe', 'zzbrokenprobe.exe',
    '-version', @RecordExtract);
  AssertEquals('bundled build asked for', 'zzbrokenprobe.exe',
    FExtracted.CommaText);
  AssertEquals('path', '', T.Path);
  AssertEquals('file name', 'zzbrokenprobe.exe', T.FileName);
  AssertEquals('Wine prefix', 'wine ', T.WinePrefix);
end;

procedure TToolDiscoveryTests.BrokenNativeToolsFallBackTogether;
var
  sRejected: String;
  Tools: TToolLocations;
begin
  // In the test folder, which is searched before PATH, so the fakes answer
  // before any real ffprobe or mkvtoolnix on this machine.
  MakeTool('ffprobe', 1); // installed but broken
  MakeTool('mkvpropedit', 0);
  MakeTool('mkvmerge', 0);
  Tools := DiscoverAllTools(FDir, True, @RecordExtract, sRejected);
  AssertEquals('only the broken one''s bundled build asked for',
    'ffprobe.exe', FExtracted.CommaText);
  AssertEquals('ffprobe: the bundled build, through Wine', 'wine ',
    Tools[etFFProbe].WinePrefix);
  // Nothing is extracted here, so whether a bundled copy is found depends
  // on this machine (an ffprobe.exe on PATH, and Wine): either way, it is
  // never the broken native build.
  AssertTrue('ffprobe: not the broken native one (' + Tools[etFFProbe].Path +
    ')', (Tools[etFFProbe].Path = '') or
    (ExtractFileName(Tools[etFFProbe].Path) = 'ffprobe.exe'));
  AssertEquals('mkvpropedit native', IncludeTrailingPathDelimiter(FDir) +
    'mkvpropedit', Tools[etMKVPropEdit].Path);
  AssertEquals('mkvmerge native', IncludeTrailingPathDelimiter(FDir) +
    'mkvmerge', Tools[etMKVMerge].Path);
  AssertEquals('mkvpropedit has no Wine', '', Tools[etMKVPropEdit].WinePrefix);
end;

procedure TToolDiscoveryTests.WindowsBuildNeedsNoWine;
var
  T: TToolLocation;
begin
  // As on Windows: the bundled .exe is the native build.
  MakeTool('zzfakeprobe.exe', 0);
  T := DiscoverTool(FDir, False, 'zzfakeprobe', 'zzfakeprobe.exe',
    '-version', @RecordExtract);
  AssertEquals('path', IncludeTrailingPathDelimiter(FDir) + 'zzfakeprobe.exe',
    T.Path);
  AssertEquals('no Wine on Windows', '', T.WinePrefix);
end;

procedure TToolDiscoveryTests.AllToolsTogether;
var
  sRejected: String;
  Tools: TToolLocations;
begin
  // As on Windows, so a real ffprobe on this machine's PATH can't answer
  // first: only the .exe names are looked for.
  MakeTool('ffprobe.exe', 0);
  MakeTool('mkvpropedit.exe', 1); // won't run
  MakeTool('mkvmerge.exe', 0);
  Tools := DiscoverAllTools(FDir, False, @RecordExtract, sRejected);
  AssertEquals('all three asked for in one go',
    'ffprobe.exe,mkvpropedit.exe,mkvmerge.exe', FExtracted.CommaText);
  AssertEquals('ffprobe', IncludeTrailingPathDelimiter(FDir) + 'ffprobe.exe',
    Tools[etFFProbe].Path);
  AssertEquals('mkvpropedit discarded', '', Tools[etMKVPropEdit].Path);
  AssertEquals('mkvmerge', IncludeTrailingPathDelimiter(FDir) +
    'mkvmerge.exe', Tools[etMKVMerge].Path);
  AssertEquals('nothing rejected beside mkvpropedit', '', sRejected);
end;
{$ENDIF}

initialization
  {$IFDEF UNIX}
  RegisterTest(TToolDiscoveryTests);
  {$ENDIF}

end.
