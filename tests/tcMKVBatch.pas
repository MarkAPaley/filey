{ Filey - tcMKVBatch.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcMKVBatch;

{ Making the renamed MKVs' edits (uMKVBatch.TMKVEditBatch): which files
  need mkvmerge, when the tools are asked for, and when the edits are
  made. On Unix a whole flush is run, with shell scripts standing in for
  mkvmerge and mkvpropedit: each mkvpropedit writes the folder it ran in
  and its arguments to a log, and notes whether its tags file was there. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uMKVBatch, uMKVEdit, uUtils,
  uRunEx, tcMKVWriter;

type
  TMKVBatchTests = class(TTestCase)
  private
    FAsked: TStringList;
    FCommands: Integer;
    FDir: String;
    FHaveTools: Boolean;
    FNotUpdated: TMKVEditJobs;
    FPhases: TStringList;
    function Batch: TMKVEditBatch;
    function NeedTools(ATools: TMKVTools): Boolean;
    procedure NotUpdated(const AJobs: TMKVEditJobs);
    procedure Progress(const APhase: String; ADone, ATotal: Integer);
    function ToolCommand(ATool: TMKVTool;
      const AParams: array of String): TRunExCommand;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ProbedJobsSkipMKVMerge;
    procedure QueuedInBatchWaitsForEnd;
    procedure DoneWithoutTheTools;
    procedure NotUpdatedMessages;
    procedure WithoutPropEditNothingRuns;
    {$IFDEF UNIX}
    procedure FlushEditsEveryFile;
    procedure FlushSkipsMKVMergeWhenAllProbed;
    procedure FlushSaysWhatFailed;
    {$ENDIF}
  end;

implementation

uses
  FileUtil;

const
  // mkvmerge -J's listing: one English subtitle track, mkvmerge id 1.
  JSON = '{"tracks":[{"id":0,"type":"video"},' +
    '{"id":1,"type":"subtitles","properties":{"language":"eng"}}]}';

procedure TMKVBatchTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-mkvbatch-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(FDir + 'a');
  ForceDirectories(FDir + 'b');
  ForceDirectories(FDir + 'tags');
  FAsked := TStringList.Create;
  FPhases := TStringList.Create;
  FPhases.Duplicates := dupIgnore;
  FPhases.Sorted := True;
  FHaveTools := True;
  FNotUpdated := nil;
  FCommands := 0;
end;

procedure TMKVBatchTests.TearDown;
begin
  FPhases.Free;
  FAsked.Free;
  DeleteDirectory(FDir, False);
end;

function TMKVBatchTests.Batch: TMKVEditBatch;
begin
  Result := TMKVEditBatch.Create;
  Result.OnNeedTools := @NeedTools;
  Result.OnNotUpdated := @NotUpdated;
  Result.OnProgress := @Progress;
  Result.OnToolCommand := @ToolCommand;
  Result.TagDir := FDir + 'tags';
end;

function TMKVBatchTests.NeedTools(ATools: TMKVTools): Boolean;
begin
  if mtMKVMerge in ATools then FAsked.Add('mkvmerge');
  if mtMKVPropEdit in ATools then FAsked.Add('mkvpropedit');
  Result := FHaveTools;
end;

procedure TMKVBatchTests.NotUpdated(const AJobs: TMKVEditJobs);
begin
  FNotUpdated := AJobs;
end;

procedure TMKVBatchTests.Progress(const APhase: String;
  ADone, ATotal: Integer);
begin
  FPhases.Add(APhase);
end;

// sh -c SCRIPT sh ARGS...: in SCRIPT, "$@" is the tool's arguments.
function TMKVBatchTests.ToolCommand(ATool: TMKVTool;
  const AParams: array of String): TRunExCommand;
var
  Args: array of String;
  i: Integer;
  sScript: String;
begin
  Inc(FCommands);
  if ATool = mtMKVMerge then
    sScript := 'echo ''' + JSON + ''''
  else
    sScript := 'printf ''%s|%s\n'' "$(basename "$PWD")" "$*" >> ''' +
      FDir + 'edits.log''; for a in "$@"; do case "$a" in global:*) ' +
      '[ -f "${a#global:}" ] && echo tags-there >> ''' + FDir +
      'edits.log'';; esac; done; case "$1" in ' +
      'Warn*) echo Warning: odd; exit 1;; ' +
      'Fail*) echo Analyzing; echo Error: no writing; exit 2;; esac';
  Args := nil;
  SetLength(Args, 3 + Length(AParams));
  Args[0] := '-c';
  Args[1] := sScript;
  Args[2] := 'sh';
  for i := 0 to High(AParams) do Args[3 + i] := AParams[i];
  Result := RunExCommand('', '/bin/sh', Args);
end;

procedure TMKVBatchTests.ProbedJobsSkipMKVMerge;
var
  Args: TStringArray;
  Jobs: TMKVEditJobs;
  Need: TIntegerArray;
begin
  Jobs := nil;
  SetLength(Jobs, 4);
  Jobs[0].SubTracks := '1:1';
  Jobs[1].SubTracks := '';     // not probed
  Jobs[2].SubTracks := '0:0';  // probed, no subtitles
  Jobs[3].SubTracks := '1:5';  // not a usable value
  Need := SubtitleArgsFromProbes(Jobs, Args);
  AssertEquals('one argument string per job', 4, Length(Args));
  AssertEquals('needing mkvmerge', 2, Length(Need));
  AssertEquals(1, Need[0]);
  AssertEquals(3, Need[1]);
  AssertTrue('probed tracks give flags', Pos('track:s1', Args[0]) > 0);
  AssertEquals('no subtitles: no flags', '', Args[2]);
end;

procedure TMKVBatchTests.QueuedInBatchWaitsForEnd;
var
  B: TMKVEditBatch;
begin
  FHaveTools := False; // nothing is run: only when Flush comes
  B := Batch;
  try
    B.BeginBatch;
    B.BeginBatch;
    B.Queue(FDir + 'a', 'x.mkv', 'x-GRP.mkv', '');
    B.EndBatch;
    AssertEquals('inner end: still queued', 1, B.Count);
    AssertEquals('not flushed yet', 0, FAsked.Count);
    B.EndBatch;
    AssertEquals('outer end: flushed', 0, B.Count);
    AssertEquals('mkvpropedit', FAsked.CommaText);
    // Outside a batch: straight away.
    B.Queue(FDir + 'a', 'y.mkv', 'y.mkv', '');
    AssertEquals(0, B.Count);
  finally
    B.Free;
  end;
end;

// Real MKVs need no tools; what isn't one still gets them.
procedure TMKVBatchTests.DoneWithoutTheTools;
var
  B: TMKVEditBatch;
  F: TStringStream;
  i: Integer;
  sFile: String;
begin
  FHaveTools := False;
  F := TStringStream.Create(SampleMKV);
  B := Batch;
  try
    for i := 1 to 3 do F.SaveToFile(FDir + 'a' + PathDelim +
      Format('Name %d.mkv', [i]));
    B.BeginBatch;
    for i := 1 to 3 do B.Queue(FDir + 'a', Format('Name %d.mkv', [i]),
      'Show.Name.S02E03.720p.HDTV.x264-KILLERS.mkv', '1:1');
    B.EndBatch;
    AssertEquals('no tool looked for', 0, FAsked.Count);
    AssertEquals('progress shown', 1, FPhases.Count);
    AssertEquals('all updated', 0, Length(FNotUpdated));
    for i := 1 to 3 do
    begin
      F.LoadFromFile(FDir + 'a' + PathDelim + Format('Name %d.mkv', [i]));
      sFile := F.DataString;
      AssertTrue('title', Pos(Format('Name %d.mkv', [i]), sFile) > 0);
      AssertTrue('group', Pos('KILLERS', sFile) > 0);
    end;
    // One of them can't be done so.
    B.BeginBatch;
    B.Queue(FDir + 'a', 'Name 1.mkv', 'Name 1.mkv', '');
    B.Queue(FDir + 'a', 'missing.mkv', 'missing.mkv', '');
    B.EndBatch;
    AssertEquals('mkvpropedit', FAsked.CommaText);
    AssertEquals('one not updated', 1, Length(FNotUpdated));
    AssertEquals('missing.mkv', FNotUpdated[0].FileName);
    AssertTrue('why', FNotUpdated[0].Why <> '');
  finally
    B.Free;
    F.Free;
  end;
end;

procedure TMKVBatchTests.NotUpdatedMessages;
var
  i: Integer;
  Jobs: TMKVEditJobs;
  s: String;
begin
  AssertEquals('none', '', NotUpdatedMessage(nil));
  Jobs := nil;
  SetLength(Jobs, 12);
  for i := 0 to High(Jobs) do
  begin
    Jobs[i].Dir := '/videos/';
    Jobs[i].FileName := Format('Name %d.mkv', [i + 1]);
    Jobs[i].Why := 'the reason';
  end;
  s := NotUpdatedMessage(Jobs);
  AssertTrue('how many', Pos('12', s) > 0);
  AssertTrue('the tenth name', Pos('Name 10.mkv', s) > 0);
  AssertEquals('not the eleventh', 0, Pos('Name 11.mkv', s));
  AssertTrue('why', Pos('Name 1.mkv: the reason', s) > 0);
  Jobs[0].Dir := '/run/user/1000/gvfs/smb-share:server=x,share=y/';
  s := NotUpdatedMessage(Jobs);
  AssertTrue('GVfs: what to do', Pos('mount -t cifs', s) > 0);
  AssertEquals('GVfs: not the bare error', 0, Pos('the reason', s));
end;

procedure TMKVBatchTests.WithoutPropEditNothingRuns;
var
  B: TMKVEditBatch;
begin
  FHaveTools := False;
  B := Batch;
  try
    B.Queue(FDir + 'a', 'x.mkv', 'x.mkv', '');
    AssertEquals('dropped', 0, B.Count);
    AssertEquals('no command made', 0, FCommands);
    AssertEquals('mkvmerge not asked for', 'mkvpropedit', FAsked.CommaText);
  finally
    B.Free;
  end;
end;

{$IFDEF UNIX}
procedure TMKVBatchTests.FlushEditsEveryFile;
var
  B: TMKVEditBatch;
  Log: TStringList;
  Tags: TStringList;
begin
  B := Batch;
  Log := TStringList.Create;
  Tags := TStringList.Create;
  try
    B.BeginBatch;
    // Probed: its flags come from its tracks.
    B.Queue(FDir + 'a', 'One.mkv',
      'Show.Name.S02E03.720p.HDTV.x264-KILLERS.mkv', '1:1');
    // Not probed: mkvmerge lists its tracks.
    B.Queue(FDir + 'b', 'Two.mkv', 'Two.mkv', '');
    B.EndBatch;
    Log.LoadFromFile(FDir + 'edits.log');
    Log.Sort;
    AssertEquals('mkvpropedit,mkvmerge', FAsked.CommaText);
    AssertEquals('both phases shown', 2, FPhases.Count);
    AssertEquals('two edits, one tags file', 3, Log.Count);
    // Each in its own folder, on its bare name, titled with it.
    AssertEquals('a|One.mkv --edit track:s1 --set flag-default=1 ' +
      '--set flag-forced=1 -e info -s title=One.mkv --tags global:' +
      FDir + 'tags' + PathDelim + 'release_group_tags_0.xml', Log[0]);
    AssertEquals('b|Two.mkv --edit track:@2 --set flag-default=1 ' +
      '--set flag-forced=1 -e info -s title=Two.mkv', Log[1]);
    AssertEquals('tags file there while it ran', 'tags-there', Log[2]);
    FindAllFiles(Tags, FDir + 'tags', '*', False);
    AssertEquals('tags file removed after', 0, Tags.Count);
  finally
    Tags.Free;
    Log.Free;
    B.Free;
  end;
end;

procedure TMKVBatchTests.FlushSkipsMKVMergeWhenAllProbed;
var
  B: TMKVEditBatch;
begin
  B := Batch;
  try
    B.Queue(FDir + 'a', 'One.mkv', 'One.mkv', '0:0');
    AssertEquals('mkvpropedit', FAsked.CommaText);
    AssertEquals('only mkvpropedit run', 1, FCommands);
    AssertTrue(FileExists(FDir + 'edits.log'));
  finally
    B.Free;
  end;
end;

// Exit code 1 is mkvpropedit's "done, with warnings"; 2 is an error.
procedure TMKVBatchTests.FlushSaysWhatFailed;
var
  B: TMKVEditBatch;
begin
  B := Batch;
  try
    B.BeginBatch;
    B.Queue(FDir + 'a', 'Fine.mkv', 'Fine.mkv', '0:0');
    B.Queue(FDir + 'a', 'Warn.mkv', 'Warn.mkv', '0:0');
    B.Queue(FDir + 'a', 'Fail.mkv', 'Fail.mkv', '0:0');
    B.EndBatch;
    AssertEquals('only the error', 1, Length(FNotUpdated));
    AssertEquals('Fail.mkv', FNotUpdated[0].FileName);
    AssertEquals('Error: no writing', FNotUpdated[0].Why);
  finally
    B.Free;
  end;
end;
{$ENDIF}

initialization
  RegisterTest(TMKVBatchTests);
end.
