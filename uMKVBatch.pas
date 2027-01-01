{ Filey - uMKVBatch.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uMKVBatch

   MKV post-processing after a rename: subtitle flags, title, release group.

   RenameListItem used to do this for each MKV right after renaming it: an
   mkvmerge run to list the subtitle tracks, then mkvpropedit to write the
   flags, title and tags - processes started (through Wine, for the bundled
   Windows builds on Linux) and waited for one file after another. Now a
   rename run (TForm1.RenameThisList, DealWithSpecialFiles) is wrapped in
   BeginBatch/EndBatch: RenameListItem only queues each renamed MKV (Queue),
   and EndBatch processes them all at once (Flush): filey changes each file
   itself (uMKVWriter), several side by side. Only a file it leaves alone
   - an unusual layout, an incomplete download - still goes to the tools,
   every mkvmerge side by side, then every mkvpropedit. The renames
   themselves, and every DBF write, still happen one at a time on the main
   thread.

   The tools are the form's: it says whether they are there (OnNeedTools,
   which can look for them again) and builds their commands
   (OnToolCommand), it shows OnProgress in the status bar, and it says which
   files neither way could change (OnNotUpdated). What each
   file is given is worked out in uMKVEdit. Tested in tests/tcMKVBatch.pas.
============================================================================== }

unit uMKVBatch;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uMKVEdit, uUtils, uRunEx;

type
  TMKVTool = (mtMKVMerge, mtMKVPropEdit);
  TMKVTools = set of TMKVTool;
  // True once ATools are there to run.
  TMKVNeedToolsFunc = function(ATools: TMKVTools): Boolean of object;
  // ATool's command with AParams.
  TMKVToolCommandFunc = function(ATool: TMKVTool;
    const AParams: array of String): TRunExCommand of object;
  // ADone of ATotal files through APhase (rsReadingMKVTracks or
  // rsUpdatingMKVTitles).
  TMKVProgressEvent = procedure(const APhase: String;
    ADone, ATotal: Integer) of object;
  // AJobs, never empty, were renamed but couldn't be given their edits.
  TMKVNotUpdatedEvent = procedure(const AJobs: TMKVEditJobs) of object;

  // The renamed MKV files waiting for their edits, and making them.
  TMKVEditBatch = class
  private
    FOnNeedTools: TMKVNeedToolsFunc;
    FOnNotUpdated: TMKVNotUpdatedEvent;
    FOnProgress: TMKVProgressEvent;
    FOnToolCommand: TMKVToolCommandFunc;
    FPhase: String;
    FQueue: TMKVEditQueue;
    FTagDir: String;
    function NeedTools(ATools: TMKVTools): Boolean;
    procedure NotUpdated(const AJobs: TMKVEditJobs);
    procedure Progress(ADone, ATotal: Integer);

  public
    constructor Create;
    // Batches nest: the edits are made once the outermost one ends.
    procedure BeginBatch;
    function Count: Integer;
    procedure EndBatch;
    // Gives every queued MKV its subtitle flags, title and release-group
    // tags: directly (EditMKV), or for a file that can't be done so, with
    // the tools, which are only looked for then. For those, a file's
    // subtitle tracks come from its probe where there was one; only the
    // others get an mkvmerge listing, all of those side by side first. Then every mkvpropedit runs at once, one per file. Each
    // command runs in the file's own folder, on its bare name - per
    // process, since the process-wide current directory can't serve
    // several commands at a time. Pumps messages while it waits; its
    // callers hold their own re-entrancy gates. Files that couldn't be
    // changed, or that need mkvpropedit when it isn't there, are logged
    // and go to OnNotUpdated.
    procedure Flush;
    // AFileName (its new name) in ADir has just been renamed from
    // AOriginalName. ASubTracks is its SubTracksFromProbe value, or '' if
    // the parse pass didn't probe it. Outside a batch it is processed
    // straight away. Main thread only (GuessReleaseGroup).
    procedure Queue(const ADir, AFileName, AOriginalName, ASubTracks: String);
    // See TMKVEditQueue.
    procedure RememberProbe(const AFileName, AProbe: String);
    function TakeProbedSubTracks(const AFileName: String): String;
    destructor Destroy; override;
    // Unassigned: the tools are taken to be there.
    property OnNeedTools: TMKVNeedToolsFunc
      read FOnNeedTools write FOnNeedTools;
    property OnNotUpdated: TMKVNotUpdatedEvent
      read FOnNotUpdated write FOnNotUpdated;
    property OnProgress: TMKVProgressEvent read FOnProgress write FOnProgress;
    // Must be assigned before anything is flushed.
    property OnToolCommand: TMKVToolCommandFunc
      read FOnToolCommand write FOnToolCommand;
    // Where each file's release-group tags file is written while its
    // mkvpropedit runs.
    property TagDir: String read FTagDir write FTagDir;
  end;

// What to tell the user about the files OnNotUpdated gives: how many, the
// first few names, and why.
function NotUpdatedMessage(const AJobs: TMKVEditJobs): String;

// Each job's subtitle-flag arguments from its probed tracks (AArgs, one per
// job). Returns the indexes of the jobs without them, which need
// mkvmerge's listing instead, in order.
function SubtitleArgsFromProbes(const AJobs: TMKVEditJobs;
  out AArgs: TStringArray): TIntegerArray;

implementation

uses
  Math, uMKVWriter, uReleaseGroup, uSmart, uStrings;

type
  // One Flush's files, changed without the tools. An object of its own, so
  // the worker threads touch nothing of the batch's.
  TDirectEdits = class
  private
    FDone: array of Boolean;
    FJobs: TMKVEditJobs;
    procedure Edit(AIndex: Integer);

  public
    constructor Create(const AJobs: TMKVEditJobs);
    // Returns the jobs that couldn't be done, in order.
    function Run(AOnProgress: TParallelProgress): TMKVEditJobs;
  end;

constructor TDirectEdits.Create(const AJobs: TMKVEditJobs);
begin
  inherited Create;
  FJobs := AJobs;
  SetLength(FDone, Length(AJobs));
end;

// One file, on a worker thread.
procedure TDirectEdits.Edit(AIndex: Integer);
var
  sFile, sWhy: String;
begin
  sFile := CombinePath(FJobs[AIndex].Dir, FJobs[AIndex].FileName);
  FDone[AIndex] := EditMKV(sFile, FJobs[AIndex].FileName,
    FJobs[AIndex].Group, sWhy);
  // Each thread has its own job, so this needs no lock.
  FJobs[AIndex].Why := sWhy;
  if FDone[AIndex] then DebugLog('EditMKV: done ' + sFile)
  else DebugLog('EditMKV: left to mkvpropedit (' + sWhy + ') ' + sFile);
end;

function TDirectEdits.Run(AOnProgress: TParallelProgress): TMKVEditJobs;
var
  i: Integer;
begin
  RunParallel(Length(FJobs), @Edit, ParallelThreadCount(4), AOnProgress);
  Result := nil;
  for i := 0 to High(FJobs) do if not FDone[i] then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := FJobs[i];
    end;
end;

// The last line of a tool's output that says anything: mkvpropedit's error.
function LastLine(const AOutput: String): String;
var
  sLine: String;
begin
  Result := '';
  for sLine in AOutput.Split([#10, #13]) do if Trim(sLine) <> '' then
      Result := Trim(sLine);
end;

function NotUpdatedMessage(const AJobs: TMKVEditJobs): String;
const
  MAX_NAMES = 10;
var
  i: Integer;
begin
  Result := '';
  if AJobs = nil then Exit;
  Result := Format(rsMKVNotUpdated, [Length(AJobs)]) + LineEnding;
  for i := 0 to Min(High(AJobs), MAX_NAMES - 1) do
    Result := Result + LineEnding + AJobs[i].FileName;
  if Length(AJobs) > MAX_NAMES then Result := Result + LineEnding + '…';
  Result := Result + LineEnding + LineEnding;
  // A share opened in the file manager (GVfs): it can't open a file for
  // both reading and writing, and the error alone doesn't say what to do.
  if Pos('/gvfs/', AJobs[0].Dir) > 0 then
    Result := Result + rsMKVNotUpdatedGVfs
  else
    Result := Result + AJobs[0].FileName + ': ' + AJobs[0].Why;
end;

// Whether mkvpropedit made its changes: 0, or 1 for done with warnings.
// RunEx gives TProcess.ExitStatus, which on Unix is the raw wait status,
// with the exit code in its second byte.
function PropEditWorked(AExitStatus: Integer): Boolean;
begin
  Result := (AExitStatus = 0) or (AExitStatus = {$IFDEF UNIX}1 shl
    8{$ELSE}1{$ENDIF});
end;

function SubtitleArgsFromProbes(const AJobs: TMKVEditJobs;
  out AArgs: TStringArray): TIntegerArray;
var
  i: Integer;
begin
  Result := nil;
  AArgs := nil;
  SetLength(AArgs, Length(AJobs));
  for i := 0 to High(AJobs) do
    if not TrySubtitleFlagArgsFromSubTracks(AJobs[i].SubTracks, AArgs[i]) then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := i;
    end;
end;

{ TMKVEditBatch }

constructor TMKVEditBatch.Create;
begin
  inherited Create;
  FQueue := TMKVEditQueue.Create;
end;

procedure TMKVEditBatch.BeginBatch;
begin
  FQueue.BeginBatch;
end;

function TMKVEditBatch.Count: Integer;
begin
  Result := FQueue.Count;
end;

procedure TMKVEditBatch.EndBatch;
begin
  if FQueue.EndBatch then Flush;
end;

procedure TMKVEditBatch.Flush;
var
  bFinished: Boolean;
  Direct: specialize TOwned<TDirectEdits>;
  Dirs, IdentifyDirs, Outputs, SubArgs, TagFiles: TStringArray;
  ExitCodes, IdentifyIdx: TIntegerArray;
  i, j, n: Integer;
  Edits, Identify: TRunExCommandArray;
  Failed, Jobs: TMKVEditJobs;
  sTagFile, sWhy: String;
begin
  if FQueue.Count = 0 then Exit;
  // Taken off the queue first: anything queued while this waits belongs
  // to the next flush.
  Jobs := FQueue.TakeAll;
  FPhase := rsUpdatingMKVTitles;
  Jobs := Direct.Own(TDirectEdits.Create(Jobs)).Run(@Progress);
  Direct.FreeInstance;
  n := Length(Jobs);
  if n = 0 then Exit;
  if not NeedTools([mtMKVPropEdit]) then
  begin
    NotUpdated(Jobs);
    Exit;
  end;
  Dirs := nil;
  SetLength(Dirs, n);
  for i := 0 to n - 1 do Dirs[i] := Jobs[i].Dir;
  // 1. Every file's subtitle flags: from its probed tracks where there are
  // some, otherwise from mkvmerge's listing. Only now, and only if some
  // file needs it: when every file was probed, mkvmerge isn't looked for
  // (or re-discovered) at all.
  IdentifyIdx := SubtitleArgsFromProbes(Jobs, SubArgs);
  if (Length(IdentifyIdx) > 0) and NeedTools([mtMKVMerge]) then
  begin
    Identify := nil;
    IdentifyDirs := nil;
    SetLength(Identify, Length(IdentifyIdx));
    SetLength(IdentifyDirs, Length(IdentifyIdx));
    for j := 0 to High(IdentifyIdx) do
    begin
      // mkvmerge's JSON listing of the file's tracks.
      Identify[j] := FOnToolCommand(mtMKVMerge,
        ['-J', Jobs[IdentifyIdx[j]].FileName]);
      IdentifyDirs[j] := Dirs[IdentifyIdx[j]];
    end;
    FPhase := rsReadingMKVTracks;
    Outputs := nil;
    RunExBatchAndWait(Identify, IdentifyDirs, Outputs, ExitCodes,
      ParallelThreadCount(4), False, @Progress);
    for j := 0 to High(IdentifyIdx) do if j <= High(Outputs) then
        SubArgs[IdentifyIdx[j]] := SubtitleFlagArgsFromJSON(Outputs[j]);
  end;
  // 2. One mkvpropedit command per file: subtitle flags, title, and the
  // release group (each file its own tags file - they run at once).
  Edits := nil;
  TagFiles := nil;
  SetLength(Edits, n);
  SetLength(TagFiles, n);
  for i := 0 to n - 1 do
  begin
    if Jobs[i].Group <> '' then
    begin
      sTagFile := CombinePath(FTagDir,
        Format('release_group_tags_%d.xml', [i]));
      if WriteReleaseGroupTagsFile(Jobs[i].Group, sTagFile) then
        TagFiles[i] := sTagFile;
    end;
    Edits[i] := FOnToolCommand(mtMKVPropEdit,
      MKVPropEditParams(Jobs[i], SubArgs[i], TagFiles[i]));
  end;
  FPhase := rsUpdatingMKVTitles;
  bFinished := RunExBatchAndWait(Edits, Dirs, Outputs, ExitCodes,
    ParallelThreadCount(4), True, @Progress);
  // A tags file is only removed once its mkvpropedit has finished with it;
  // if the wait was given up (a hung mkvpropedit), the rest stay behind
  // and are simply overwritten next time.
  for i := 0 to n - 1 do if (TagFiles[i] <> '') and
      (bFinished or (ExitCodes[i] <> -1)) then DeleteIfExists(TagFiles[i]);
  Failed := nil;
  for i := 0 to n - 1 do if not PropEditWorked(ExitCodes[i]) then
    begin
      // Without a word from mkvpropedit, why EditMKV couldn't do it stays.
      sWhy := LastLine(Outputs[i]);
      if sWhy <> '' then Jobs[i].Why := sWhy;
      SetLength(Failed, Length(Failed) + 1);
      Failed[High(Failed)] := Jobs[i];
    end;
  NotUpdated(Failed);
end;

function TMKVEditBatch.NeedTools(ATools: TMKVTools): Boolean;
begin
  Result := (not Assigned(FOnNeedTools)) or FOnNeedTools(ATools);
end;

procedure TMKVEditBatch.NotUpdated(const AJobs: TMKVEditJobs);
var
  Job: TMKVEditJob;
begin
  if AJobs = nil then Exit;
  for Job in AJobs do LogError('MKV not updated: ' +
      CombinePath(Job.Dir, Job.FileName) + ': ' + Job.Why);
  if Assigned(FOnNotUpdated) then FOnNotUpdated(AJobs);
end;

procedure TMKVEditBatch.Progress(ADone, ATotal: Integer);
begin
  if Assigned(FOnProgress) then FOnProgress(FPhase, ADone, ATotal);
end;

procedure TMKVEditBatch.Queue(
  const ADir, AFileName, AOriginalName, ASubTracks: String);
var
  Job: TMKVEditJob;
  sNotes, sOriginal: String;
begin
  Job.Dir := ADir;
  Job.FileName := AFileName;
  Job.SubTracks := ASubTracks;
  Job.Why := '';
  // Without the user's {notes}, which can look like a group.
  SplitNotes(AOriginalName, sOriginal, sNotes);
  Job.Group := GuessReleaseGroup(sOriginal);
  DebugLog('TMKVEditBatch.Queue: release group for ' +
    AOriginalName + ' = "' + Job.Group + '"');
  if FQueue.Add(Job) then Flush;
end;

procedure TMKVEditBatch.RememberProbe(const AFileName, AProbe: String);
begin
  FQueue.RememberProbe(AFileName, AProbe);
end;

function TMKVEditBatch.TakeProbedSubTracks(const AFileName: String): String;
begin
  Result := FQueue.TakeProbedSubTracks(AFileName);
end;

destructor TMKVEditBatch.Destroy;
begin
  FQueue.Free;
  inherited Destroy;
end;

end.
