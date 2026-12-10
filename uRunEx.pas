{ Filey - uRunEx.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uRunEx

   Running other programs, and running jobs side by side: RunEx (one
   command, waited for), RunExBatchAndWait (many at once, the window kept
   responsive), RunParallel (jobs of this program's own on worker
   threads), and the tool checks built on them (GetToolVer, ToolRunsOK).
   Moved out of uUtils, which no longer runs anything itself. Tested in
   tests/tcUtils.pas.

   NOTE ON RUNEX:
   Always use this unit's safer RunEx, rather than naked Process.RunCommand.
   Call graph (sync/async/batch all funnel into RunExDrain):
     RunEx(sCmd)/RunEx(sCmd,exitcode)  -> RunExCore -> RunExDrain
     RunEx(exe,params,exitcode)        -> RunExDrain directly (no parsing needed)
     RunExAsync                        -> TRunExThread -> RunExCore -> RunExDrain
     RunExBatch                        -> TRunExBatchCoordinator -> N x TRunExThread -> RunExCore -> RunExDrain
   On a TRunExThread nothing is logged: the command line is logged on the
   main thread before the thread starts, and a failure to start it once the
   thread is done. That dates from when DebugLog and LogError weren't
   thread-safe. They are now (uBaseUtils' LogLock - RunParallel jobs log
   from worker threads), so this is no longer required, but it keeps each
   command's start line and its failure line in launch order in the logs.
============================================================================== }

unit uRunEx;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uUtils;

type
  // =============================================================================
  //  RunEx() THREADING TYPES
  // =============================================================================
  // Callback for a single asynchronous RunEx call (see RunExAsync). Always
  // invoked on the main thread, so it is safe to touch the UI from here.
  TRunExCallback = procedure(const AOutput: String;
    AExitCode: Integer) of object;
  // Fired once per finished command line in a RunExBatch call, in whatever
  // order the commands happen to complete (not necessarily AIndex order).
  // Always invoked on the main thread.
  TRunExBatchItemCallback = procedure(AIndex: Integer;
    const ACommandLine: String; const AOutput: String;
    AExitCode: Integer) of object;
  // Fired once, after every command line passed to RunExBatch has finished.
  // Always invoked on the main thread.
  TRunExBatchCompleteCallback =
    procedure(ASucceededCount, AFailedCount: Integer) of object;
  // One program and its arguments, kept apart. A single command line has
  // to be split back into arguments, and TProcess's splitter has no way to
  // escape a quote - so a file name holding one (allowed on Linux) would
  // come out as different arguments, and one with a space in an unquoted
  // part (a tool in "Program Files") as two. With Executable set, Params
  // go to the program exactly as given; with Executable '', CommandLine is
  // run the older way. Made by RunExCommand.
  TRunExCommand = record
    Executable: String;
    Params: TStringArray;
    CommandLine: String;
  end;
  TRunExCommandArray = array of TRunExCommand;
  // =============================================================================
  //  RunParallel() / RunExBatchAndWait() TYPES
  // =============================================================================
  // One job of a RunParallel call, run on a worker thread. It must not touch
  // the LCL, any TDbf, or anything else the main thread may be using; it
  // works only on data prepared for it beforehand, at its own AIndex.
  // DebugLog and LogError are safe to call from it.
  TParallelJob = procedure(AIndex: Integer) of object;
  // How many jobs (or commands) have finished, of how many. Main thread.
  TParallelProgress = procedure(ADone, ATotal: Integer) of object;
  // Asked now and then on the main thread; True stops RunParallel handing
  // out jobs that haven't started yet.
  TParallelCancelCheck = function: Boolean of object;

// The first line AExecutable prints when run with AVersionArg, or
// rsNoVersionFound if it couldn't be started or printed nothing.
function GetToolVer(const AExecutable: String;
  const AVersionArg: String = '--version'): String;

function RunEx(const sCommandLine: String;
  bRedirectErr: Boolean = False): String; overload;
function RunEx(const sCommandLine: String; out AExitCode: Integer;
  bRedirectErr: Boolean = False): String; overload;
function RunEx(const AExecutable: String; const AParams: array of String;
  out AExitCode: Integer; bRedirectErr: Boolean = False): String; overload;
function RunEx(const ACommand: TRunExCommand; out AExitCode: Integer;
  bRedirectErr: Boolean = False): String; overload;
// AExecutable run with AParams - or, if AWinePrefix isn't blank, Wine
// running AExecutable with them (the bundled Windows tools on Linux).
function RunExCommand(const AWinePrefix, AExecutable: String;
  const AParams: array of String): TRunExCommand;
// ACommand as one line, for logs and messages only: it is never run.
function RunExCommandText(const ACommand: TRunExCommand): String;
// Runs ACommandLines through RunExBatch (in ACurrentDirs, as above) and
// waits for them, keeping the window responsive (Application.
// ProcessMessages), then returns each command's output and exit code at
// the same index. AOnProgress, if given, is told as commands finish.
// Returns False only if it stopped waiting: no command finished for
// AStallMs (0: never stop). The commands still running then finish on
// their own, and their results are dropped; AOutputs holds '' and
// AExitCodes -1 for them.
function RunExBatchAndWait(const ACommandLines, ACurrentDirs: array of String;
  out AOutputs: TStringArray; out AExitCodes: TIntegerArray;
  AMaxConcurrency: Integer = 4; bRedirectErr: Boolean = False;
  AOnProgress: TParallelProgress = nil; AStallMs: QWord = 120000): Boolean;
  overload;
// The same for commands kept as program and arguments (TRunExCommand):
// what a file name goes into, so it reaches the program unchanged.
function RunExBatchAndWait(const ACommands: array of TRunExCommand;
  const ACurrentDirs: array of String;
  out AOutputs: TStringArray; out AExitCodes: TIntegerArray;
  AMaxConcurrency: Integer = 4; bRedirectErr: Boolean = False;
  AOnProgress: TParallelProgress = nil; AStallMs: QWord = 120000): Boolean;
  overload;
// Runs AJob(0) .. AJob(ACount - 1) on up to AMaxThreads worker threads
// and waits for all of them, keeping the window responsive (Application.
// ProcessMessages). AOnProgress, if given, is told as jobs finish;
// ACancelCheck, if given, can stop jobs that haven't started yet. An
// exception in a job is caught, logged and counted as that job failing;
// the other jobs carry on. Returns the number of jobs that ran to the end
// without one. With one job, one thread or no thread support, the jobs
// simply run here, on the main thread.
function RunParallel(ACount: Integer; AJob: TParallelJob;
  AMaxThreads: Integer; AOnProgress: TParallelProgress = nil;
  ACancelCheck: TParallelCancelCheck = nil): Integer;
// Worker threads worth starting for disk- or process-bound jobs: the
// processor count, but never fewer than 2 nor more than AMax.
function ParallelThreadCount(AMax: Integer = 8): Integer;

// True if AExePath (through Wine when AWinePrefix isn't blank) runs and
// exits with 0 when given AVersionArg.
function ToolRunsOK(const AWinePrefix, AExePath: String;
  const AVersionArg: String = '--version'): Boolean;

implementation

uses
  Forms, Math, Process, uBaseUtils, uManagedUtils, uStrings;

// Configures, launches and drains an already-populated process. Both RunEx
// forms funnel through here so options, error handling and pipe draining
// exist in exactly one place. ADescription is for the error log only.
// AStartError, when given (by a TRunExThread), receives the reason the
// process couldn't be started instead of it being logged here; the thread's
// starter logs it on the main thread (see "NOTE ON RUNEX" at the top).
function RunExDrain(var AProc: TSmartProcess; const ADescription: String;
  bRedirectErr: Boolean; out AExitCode: Integer;
  AStartError: PString = nil): String;
const
  READ_BYTES = 4096;
type
  TByteArray = array[0..READ_BYTES - 1] of byte;
var
  MS: TSmartMemoryStream;
  Buffer: TByteArray;
  ReadLen: Integer;
  bGotData: Boolean;
begin
  AExitCode := -1;
  Buffer := Default(TByteArray);
  AProc.Value.Options := [poNoConsole, poUsePipes];
  if bRedirectErr then AProc.Value.Options :=
      AProc.Value.Options + [poStderrToOutPut];
  // Windows only, ignored elsewhere. poNoConsole already suppresses the
  // console box for a console tool; this additionally stops a GUI child
  // flashing a window. Every current caller is a console tool.
  AProc.Value.ShowWindow := swoHIDE;
  try
    AProc.Value.Execute;
  except
    on E: Exception do
    begin
      if Assigned(AStartError) then
        AStartError^ := E.ClassName + ': ' + E.Message
      else
        LogError(sb(['RunEx could not start: ', ADescription]), E);
      Exit('');
    end;
  end;
  while AProc.Value.Running or (AProc.Value.Output.NumBytesAvailable > 0) or
    ((not bRedirectErr) and (AProc.Value.Stderr.NumBytesAvailable > 0)) do
  begin
    bGotData := False;
    if AProc.Value.Output.NumBytesAvailable > 0 then
    begin
      ReadLen := AProc.Value.Output.Read(Buffer[0], SizeOf(Buffer));
      if ReadLen > 0 then
      begin
        MS.Value.Write(Buffer[0], ReadLen);
        bGotData := True;end;
    end;
    if (not bRedirectErr) and (AProc.Value.Stderr.NumBytesAvailable > 0) then
    begin
      // Drained and DISCARDED - see the note in the string overload.
      ReadLen := AProc.Value.Stderr.Read(Buffer[0], SizeOf(Buffer));
      if ReadLen > 0 then bGotData := True;
    end;
    if not bGotData then Sleep(1);
  end;
  AExitCode := AProc.Value.ExitStatus;
  Result := MS.AsString;
end;

// AStartError: see RunExDrain. Given only by a TRunExThread, which is also
// why the command line isn't logged here then (its starter logs it).
// ACurrentDir: the process's working directory ('' for the program's own).
function RunExCore(const sCommandLine: String; bRedirectErr: Boolean;
  out AExitCode: Integer; AStartError: PString = nil;
  const ACurrentDir: String = ''): String;
var
  Proc: TSmartProcess;
begin
  if IsDebugBuild and not Assigned(AStartError) then
    DebugLog(sb(['RunEx: ', sCommandLine]));
  Proc.ParseCommandLine(sCommandLine);
  if ACurrentDir <> '' then Proc.Value.CurrentDirectory := ACurrentDir;
  Result := RunExDrain(Proc, sCommandLine, bRedirectErr, AExitCode,
    AStartError);
end;

// RunExCore for a TRunExCommand: its Params go to the program as they
// are, with no command line in between to split them again.
function RunExCoreCommand(const ACommand: TRunExCommand;
  bRedirectErr: Boolean; out AExitCode: Integer; AStartError: PString = nil;
  const ACurrentDir: String = ''): String;
var
  Proc: TSmartProcess;
  s: String;
begin
  if ACommand.Executable = '' then
    Exit(RunExCore(ACommand.CommandLine, bRedirectErr, AExitCode,
      AStartError, ACurrentDir));
  if IsDebugBuild and not Assigned(AStartError) then
    DebugLog(sb(['RunEx: ', RunExCommandText(ACommand)]));
  Proc.Value.Executable := ACommand.Executable;
  for s in ACommand.Params do Proc.Value.Parameters.Add(s);
  if ACurrentDir <> '' then Proc.Value.CurrentDirectory := ACurrentDir;
  Result := RunExDrain(Proc, RunExCommandText(ACommand), bRedirectErr,
    AExitCode, AStartError);
end;

function RunExCommand(const AWinePrefix, AExecutable: String;
  const AParams: array of String): TRunExCommand;
var
  i, iFirst: Integer;
begin
  Result := Default(TRunExCommand);
  iFirst := 0;
  if Trim(AWinePrefix) <> '' then
  begin
    Result.Executable := Trim(AWinePrefix);
    SetLength(Result.Params, Length(AParams) + 1);
    Result.Params[0] := AExecutable;
    iFirst := 1;
  end
  else
  begin
    Result.Executable := AExecutable;
    SetLength(Result.Params, Length(AParams));
  end;
  for i := 0 to High(AParams) do Result.Params[iFirst + i] := AParams[i];
end;

function RunExCommandText(const ACommand: TRunExCommand): String;
var
  s: String;
begin
  if ACommand.Executable = '' then Exit(ACommand.CommandLine);
  Result := ACommand.Executable.Quote;
  for s in ACommand.Params do Result := sb([Result, ' ', s.Quote]);
end;

// A one-string command as a TRunExCommand, for the code paths that take
// both.
function CommandFromLine(const sCommandLine: String): TRunExCommand;
begin
  Result := Default(TRunExCommand);
  Result.CommandLine := sCommandLine;
end;

// Main thread only: what RunExCore leaves unlogged on a TRunExThread.
procedure LogRunExStart(const sCommandLine: String);
begin
  if IsDebugBuild then DebugLog(sb(['RunEx (thread): ', sCommandLine]));
end;

procedure LogRunExStartError(const sCommandLine, AStartError: String);
begin
  if AStartError <> '' then
    LogError(sb(['RunEx could not start: ', sCommandLine, ' - ',
      AStartError]));
end;

type
  // Runs one RunExCore call on a background thread. Used standalone by
  // RunExAsync (FCallback assigned, OnTerminate wired to its own
  // DoSingleCallback), and pooled by TRunExBatchCoordinator (FCallback left
  // nil, OnTerminate re-pointed at the coordinator instead).
  TRunExThread = class(TThread)
  private
    FBatchIndex: Integer;
    FCallback: TRunExCallback;
    FCommand: TRunExCommand;
    FCurrentDir: String;
    FExitCode: Integer;
    FOutput: String;
    FRedirectErr: Boolean;
    // Why the process couldn't be started ('' if it was). Logged on the
    // main thread, once the thread is done (DoSingleCallback,
    // TRunExBatchCoordinator.ThreadTerminated).
    FStartError: String;
    procedure DoSingleCallback(Sender: TObject);

  protected
    procedure Execute; override;

  public
    constructor Create(const ACommand: TRunExCommand; ARedirectErr: Boolean;
      ACallback: TRunExCallback; ABatchIndex: Integer = -1;
      const ACurrentDir: String = '');
    function CommandLine: String; // for logs and callbacks
    property BatchIndex: Integer read FBatchIndex;
    property ExitCode: Integer read FExitCode;
    property Output: String read FOutput;
    property StartError: String read FStartError;
  end;

  // Keeps up to AMaxConcurrency TRunExThread instances in flight at once
  // for RunExBatch, topping the pool back up every time one finishes.
  // Self-owned: created on Start, frees itself once every command line has
  // completed, so callers never need to (and must not) free it manually.
  TRunExBatchCoordinator = class
  private
    FCommands: TRunExCommandArray;
    FCurrentDirs: array of String;
    FCompleteCallback: TRunExBatchCompleteCallback;
    FCompletedCount: Integer;
    FFailedCount: Integer;
    FItemCallback: TRunExBatchItemCallback;
    FMaxConcurrency: Integer;
    FNextIndex: Integer;
    FRedirectErr: Boolean;
    FSucceededCount: Integer;
    procedure LaunchNext;
    procedure ThreadTerminated(Sender: TObject);

  public
    constructor Create(const ACommands: array of TRunExCommand;
      const ACurrentDirs: array of String;
      AItemCallback: TRunExBatchItemCallback;
      ACompleteCallback: TRunExBatchCompleteCallback;
      AMaxConcurrency: Integer; ARedirectErr: Boolean);
    procedure Start;
  end;

function RunEx(const sCommandLine: String;
  bRedirectErr: Boolean = False): String; overload;
var
  LExitCode: Integer;
begin
  Result := RunExCore(sCommandLine, bRedirectErr, LExitCode);
end;

function RunEx(const sCommandLine: String; out AExitCode: Integer;
  bRedirectErr: Boolean = False): String; overload;
begin
  Result := RunExCore(sCommandLine, bRedirectErr, AExitCode);
end;

function RunEx(const AExecutable: String; const AParams: array of String;
  out AExitCode: Integer; bRedirectErr: Boolean = False): String; overload;
var
  Proc: TSmartProcess;
  s: String;
begin
  Proc.Value.Executable := AExecutable;
  for s in AParams do Proc.Value.Parameters.Add(s);
  if IsDebugBuild then DebugLog(
      sb(['RunEx: ', AExecutable, ' ', string.Join(' ', AParams)]));
  Result := RunExDrain(Proc, AExecutable, bRedirectErr, AExitCode);
end;

function RunEx(const ACommand: TRunExCommand; out AExitCode: Integer;
  bRedirectErr: Boolean = False): String; overload;
begin
  Result := RunExCoreCommand(ACommand, bRedirectErr, AExitCode);
end;

constructor TRunExThread.Create(const ACommand: TRunExCommand;
  ARedirectErr: Boolean; ACallback: TRunExCallback; ABatchIndex: Integer;
  const ACurrentDir: String);
begin
  inherited Create(True); // create suspended; caller starts it explicitly
  FreeOnTerminate := True;
  FCommand := ACommand;
  FRedirectErr := ARedirectErr;
  FCallback := ACallback;
  FBatchIndex := ABatchIndex;
  FCurrentDir := ACurrentDir;
  FExitCode := -1;
  if Assigned(FCallback) then OnTerminate := @DoSingleCallback;
end;

procedure TRunExThread.Execute;
begin
  FOutput := RunExCoreCommand(FCommand, FRedirectErr, FExitCode, @FStartError,
    FCurrentDir);
end;

// TThread.OnTerminate is always dispatched via Synchronize, so this (like
// TRunExBatchCoordinator.ThreadTerminated below) always runs on the main
// thread and is safe to use for UI updates.
procedure TRunExThread.DoSingleCallback(Sender: TObject);
begin
  LogRunExStartError(CommandLine, FStartError);
  if Assigned(FCallback) then FCallback(FOutput, FExitCode);
end;

function TRunExThread.CommandLine: String;
begin
  Result := RunExCommandText(FCommand);
end;

// Fire-and-forget async version of RunEx: launches the command on a
// background thread and returns immediately, so the caller (typically the
// UI thread) never blocks. ACallback is invoked once the command finishes,
// marshalled back onto the main thread automatically.
procedure RunExAsync(const sCommandLine: String; ACallback: TRunExCallback;
  bRedirectErr: Boolean = False);
begin
  LogRunExStart(sCommandLine);
  TRunExThread.Create(CommandFromLine(sCommandLine), bRedirectErr,
    ACallback).Start;
end;

constructor TRunExBatchCoordinator.Create(
  const ACommands: array of TRunExCommand;
  const ACurrentDirs: array of String;
  AItemCallback: TRunExBatchItemCallback;
  ACompleteCallback: TRunExBatchCompleteCallback; AMaxConcurrency: Integer;
  ARedirectErr: Boolean);
var
  i: Integer;
begin
  inherited Create;
  SetLength(FCommands, System.Length(ACommands));
  SetLength(FCurrentDirs, System.Length(ACommands));
  for i := 0 to High(ACommands) do
  begin
    FCommands[i] := ACommands[i];
    if i <= High(ACurrentDirs) then FCurrentDirs[i] := ACurrentDirs[i]
    else
      FCurrentDirs[i] := '';
  end;
  FItemCallback := AItemCallback;
  FCompleteCallback := ACompleteCallback;
  FMaxConcurrency := AMaxConcurrency;
  if FMaxConcurrency < 1 then FMaxConcurrency := 1;
  FRedirectErr := ARedirectErr;
  FNextIndex := 0;
  FCompletedCount := 0;
  FSucceededCount := 0;
  FFailedCount := 0;
end;

procedure TRunExBatchCoordinator.LaunchNext;
var
  LThread: TRunExThread;
begin
  // Keep the pipeline topped up: launch more until either the concurrency
  // cap is reached or every command line has been submitted.
  while ((FNextIndex - FCompletedCount) < FMaxConcurrency) and
    (FNextIndex < System.Length(FCommands)) do
  begin
    LThread := TRunExThread.Create(FCommands[FNextIndex],
      FRedirectErr, nil, FNextIndex, FCurrentDirs[FNextIndex]);
    LThread.OnTerminate := @ThreadTerminated;
    LogRunExStart(RunExCommandText(FCommands[FNextIndex]));
    Inc(FNextIndex);
    LThread.Start;
  end;
end;

procedure TRunExBatchCoordinator.ThreadTerminated(Sender: TObject);
var
  LThread: TRunExThread;
begin
  LThread := TRunExThread(Sender);
  LogRunExStartError(LThread.CommandLine, LThread.StartError);
  Inc(FCompletedCount);
  if LThread.ExitCode = 0 then Inc(FSucceededCount)
  else Inc(FFailedCount);
  if Assigned(FItemCallback) then
    FItemCallback(LThread.BatchIndex, LThread.CommandLine, LThread.Output,
      LThread.ExitCode);
  if FCompletedCount = System.Length(FCommands) then
  begin
    if Assigned(FCompleteCallback) then
      FCompleteCallback(FSucceededCount, FFailedCount);
    Free; // self-owned: nothing else references this coordinator
  end
  else
    LaunchNext;
end;

procedure TRunExBatchCoordinator.Start;
begin
  if System.Length(FCommands) = 0 then
  begin
    if Assigned(FCompleteCallback) then FCompleteCallback(0, 0);
    Free;
    Exit;
  end;
  LaunchNext;
end;

function CommandsFromLines(
  const ACommandLines: array of String): TRunExCommandArray;
var
  i: Integer;
begin
  Result := nil;
  SetLength(Result, System.Length(ACommandLines));
  for i := 0 to High(ACommandLines) do
    Result[i] := CommandFromLine(ACommandLines[i]);
end;

// Runs many command lines in parallel, at most AMaxConcurrency at a time,
// re-filling the pool as each one finishes. AItemCallback fires per command
// (completion order, not submission order); ACompleteCallback fires once
// after the whole batch is done. Both callbacks are marshalled onto the
// main thread automatically.
procedure RunExBatch(const ACommandLines: array of String;
  AItemCallback: TRunExBatchItemCallback;
  ACompleteCallback: TRunExBatchCompleteCallback = nil;
  AMaxConcurrency: Integer = 4; bRedirectErr: Boolean = False); overload;
begin
  TRunExBatchCoordinator.Create(CommandsFromLines(ACommandLines), [],
    AItemCallback, ACompleteCallback, AMaxConcurrency, bRedirectErr).Start;
end;

// The same, with each command run in its own working directory:
// ACurrentDirs[i] for ACommandLines[i] ('' or a missing entry: the
// program's own). Unlike SetCurrentDir, that is per process, so it is safe
// with several commands running at once.
procedure RunExBatch(const ACommandLines, ACurrentDirs: array of String;
  AItemCallback: TRunExBatchItemCallback;
  ACompleteCallback: TRunExBatchCompleteCallback = nil;
  AMaxConcurrency: Integer = 4; bRedirectErr: Boolean = False); overload;
begin
  TRunExBatchCoordinator.Create(CommandsFromLines(ACommandLines),
    ACurrentDirs, AItemCallback, ACompleteCallback, AMaxConcurrency,
    bRedirectErr).Start;
end;

type
  // RunExBatchAndWait's side of a RunExBatch: collects the results. Lives
  // until the batch's completion callback, which normally comes before
  // RunExBatchAndWait returns; if it stopped waiting (a stall), the waiter
  // is Abandoned instead and frees itself when the batch does finish, so a
  // late callback never reaches freed memory.
  TRunExWaiter = class
  public
    Abandoned: Boolean;
    AllDone: Boolean;
    DoneCount: Integer;
    ExitCodes: TIntegerArray;
    Outputs: TStringArray;
    procedure ItemDone(AIndex: Integer; const {%H-}ACommandLine: String;
      const AOutput: String; AExitCode: Integer);
    procedure BatchDone({%H-}ASucceededCount, {%H-}AFailedCount: Integer);
  end;

procedure TRunExWaiter.ItemDone(AIndex: Integer; const ACommandLine: String;
  const AOutput: String; AExitCode: Integer);
begin
  Inc(DoneCount);
  if (AIndex < 0) or (AIndex > High(Outputs)) then Exit;
  Outputs[AIndex] := AOutput;
  ExitCodes[AIndex] := AExitCode;
end;

procedure TRunExWaiter.BatchDone(ASucceededCount, AFailedCount: Integer);
begin
  AllDone := True;
  if Abandoned then Free;
end;

function RunExBatchAndWait(const ACommandLines, ACurrentDirs: array of String;
  out AOutputs: TStringArray; out AExitCodes: TIntegerArray;
  AMaxConcurrency: Integer; bRedirectErr: Boolean;
  AOnProgress: TParallelProgress; AStallMs: QWord): Boolean;
begin
  Result := RunExBatchAndWait(CommandsFromLines(ACommandLines), ACurrentDirs,
    AOutputs, AExitCodes, AMaxConcurrency, bRedirectErr, AOnProgress,
    AStallMs);
end;

function RunExBatchAndWait(const ACommands: array of TRunExCommand;
  const ACurrentDirs: array of String;
  out AOutputs: TStringArray; out AExitCodes: TIntegerArray;
  AMaxConcurrency: Integer; bRedirectErr: Boolean;
  AOnProgress: TParallelProgress; AStallMs: QWord): Boolean;
var
  i, iCount, iLastDone: Integer;
  LastProgress: QWord;
  Waiter: TRunExWaiter;
begin
  Result := True;
  iCount := System.Length(ACommands);
  AOutputs := nil;
  AExitCodes := nil;
  SetLength(AOutputs, iCount);
  SetLength(AExitCodes, iCount);
  for i := 0 to iCount - 1 do AExitCodes[i] := -1;
  if iCount = 0 then Exit;
  Waiter := TRunExWaiter.Create;
  SetLength(Waiter.Outputs, iCount);
  SetLength(Waiter.ExitCodes, iCount);
  for i := 0 to iCount - 1 do Waiter.ExitCodes[i] := -1;
  try
    TRunExBatchCoordinator.Create(ACommands, ACurrentDirs, @Waiter.ItemDone,
      @Waiter.BatchDone, AMaxConcurrency, bRedirectErr).Start;
  except
    on E: Exception do
    begin
      // Not even started: nothing will call the waiter back, unless some
      // threads did start - then it must stay, and free itself.
      LogError('RunExBatchAndWait: could not start the batch', E);
      Waiter.Abandoned := True;
      Exit(False);
    end;
  end;
  // Results arrive through TThread.Synchronize, which ProcessMessages
  // services.
  iLastDone := -1;
  LastProgress := GetTickCount64;
  while not Waiter.AllDone do
  begin
    Application.ProcessMessages;
    if Waiter.DoneCount <> iLastDone then
    begin
      iLastDone := Waiter.DoneCount;
      LastProgress := GetTickCount64;
      if Assigned(AOnProgress) then AOnProgress(iLastDone, iCount);
    end
    else if (AStallMs > 0) and (GetTickCount64 - LastProgress >= AStallMs) then
    begin
      LogError(sb(['RunExBatchAndWait: nothing finished for ',
        AStallMs div 1000, ' seconds; stopped waiting after ',
        Waiter.DoneCount, ' of ', iCount, ' commands']));
      Result := False;
      Break;
    end;
    if not Waiter.AllDone then Sleep(10);
  end;
  for i := 0 to iCount - 1 do
  begin
    AOutputs[i] := Waiter.Outputs[i];
    AExitCodes[i] := Waiter.ExitCodes[i];
  end;
  if Waiter.AllDone then Waiter.Free
  else
  begin
    // Its outputs were just copied; whatever arrives from now on is
    // dropped, and BatchDone frees it.
    SetLength(Waiter.Outputs, 0);
    SetLength(Waiter.ExitCodes, 0);
    Waiter.Abandoned := True;
  end;
end;

function ParallelThreadCount(AMax: Integer): Integer;
begin
  Result := Max(2, Min(AMax, Integer(TThread.ProcessorCount)));
end;

type
  // What a RunParallel call's worker threads share. Only the main thread
  // creates and frees it, after every worker has finished.
  TParallelRun = class
  public
    Aborted: Boolean; // set by the main thread; read by the workers
    Count: Integer;
    Done: LongInt;    // InterLockedIncrement'ed by the workers
    Errors: TStringArray; // one per job; '' unless it raised
    Job: TParallelJob;
    Next: LongInt;    // InterLockedIncrement'ed by the workers
    // (System.InterLockedIncrement, qualified on purpose: see uUtils' uses)
    // The job at the index handed out next, or -1 once there are none (or
    // the run was cancelled). Called on the worker threads.
    function TakeNext: Integer;
    // Runs one job, catching anything it raises.
    procedure RunJob(AIndex: Integer);
  end;

  TParallelWorker = class(TThread)
  private
    FRun: TParallelRun;
  protected
    procedure Execute; override;
  public
    constructor Create(ARun: TParallelRun);
  end;

function TParallelRun.TakeNext: Integer;
begin
  if Aborted then Exit(-1);
  Result := System.InterLockedIncrement(Next) - 1;
  if Result >= Count then Result := -1;
end;

procedure TParallelRun.RunJob(AIndex: Integer);
begin
  try
    Job(AIndex);
  except
    on E: Exception do Errors[AIndex] := E.ClassName + ': ' + E.Message;
  end;
  System.InterLockedIncrement(Done);
end;

constructor TParallelWorker.Create(ARun: TParallelRun);
begin
  inherited Create(True); // started by RunParallel
  FreeOnTerminate := False; // RunParallel waits for it and frees it
  FRun := ARun;
end;

procedure TParallelWorker.Execute;
var
  i: Integer;
begin
  i := FRun.TakeNext;
  while i >= 0 do
  begin
    FRun.RunJob(i);
    i := FRun.TakeNext;
  end;
end;

function RunParallel(ACount: Integer; AJob: TParallelJob;
  AMaxThreads: Integer; AOnProgress: TParallelProgress;
  ACancelCheck: TParallelCancelCheck): Integer;
var
  i, iLastDone, iThreads: Integer;
  Run: TParallelRun;
  Workers: array of TParallelWorker;

  function AllWorkersFinished: Boolean;
  var
    w: TParallelWorker;
  begin
    for w in Workers do
      if not w.Finished then Exit(False);
    Result := True;
  end;

begin
  Result := 0;
  if (ACount <= 0) or not Assigned(AJob) then Exit;
  Run := TParallelRun.Create;
  Workers := nil;
  try
    Run.Count := ACount;
    Run.Job := AJob;
    SetLength(Run.Errors, ACount);
    iThreads := Min(AMaxThreads, ACount);
    // Start the workers. One that can't be created (no thread support, out
    // of resources) just means fewer; with none at all, the loop below
    // does every job here.
    if iThreads > 1 then
      for i := 1 to iThreads do
      try
        SetLength(Workers, System.Length(Workers) + 1);
        Workers[High(Workers)] := TParallelWorker.Create(Run);
        Workers[High(Workers)].Start;
      except
        on E: Exception do
        begin
          SetLength(Workers, System.Length(Workers) - 1);
          DebugLog('RunParallel: could not start worker thread: ' +
            E.Message);
          Break;
        end;
      end;
    if System.Length(Workers) = 0 then
    begin
      // On this thread, one job at a time, keeping the window alive.
      i := Run.TakeNext;
      while i >= 0 do
      begin
        Run.RunJob(i);
        if Assigned(AOnProgress) then AOnProgress(Run.Done, ACount);
        Application.ProcessMessages;
        if Assigned(ACancelCheck) and ACancelCheck() then Run.Aborted := True;
        i := Run.TakeNext;
      end;
    end
    else
    begin
      iLastDone := -1;
      while not AllWorkersFinished do
      begin
        Application.ProcessMessages;
        if (not Run.Aborted) and Assigned(ACancelCheck) and ACancelCheck() then
          Run.Aborted := True;
        if Assigned(AOnProgress) and (Run.Done <> iLastDone) then
        begin
          iLastDone := Run.Done;
          AOnProgress(iLastDone, ACount);
        end;
        Sleep(5);
      end;
      for i := 0 to High(Workers) do
      begin
        Workers[i].WaitFor;
        FreeAndNil(Workers[i]);
      end;
      if Assigned(AOnProgress) and (Run.Done <> iLastDone) then
        AOnProgress(Run.Done, ACount);
    end;
    Result := Run.Done;
    for i := 0 to ACount - 1 do
      if Run.Errors[i] <> '' then
      begin
        Dec(Result);
        LogError(sb(['RunParallel: job ', i, ' failed - ', Run.Errors[i]]));
      end;
  finally
    // Workers are only ever left here if an exception escaped the loop
    // above; they still hold Run, so wait for them before freeing it.
    for i := 0 to High(Workers) do
      if Assigned(Workers[i]) then
      begin
        Run.Aborted := True;
        Workers[i].WaitFor;
        Workers[i].Free;
      end;
    Run.Free;
  end;
end;

function GetToolVer(const AExecutable: String;
  const AVersionArg: String = '--version'): String;
var
  sOut: String;
  iExitCode: Integer;
  SL: TSmartStrings; // Managed record - no .Free required!
begin
  Result := rsNoVersionFound;
  sOut := RunEx(AExecutable, [AVersionArg], iExitCode);
  if iExitCode <> -1 then // -1 means RunEx couldn't even start the process
  begin
    SL.Value.Text := Trim(sOut);
    if SL.Value.Count > 0 then Result := SL.Value[0];
  end;
end;

function ToolRunsOK(const AWinePrefix, AExePath: String;
  const AVersionArg: String = '--version'): Boolean;
var
  sOut: String;
  iExit: Integer;
begin
  // Mirrors the way every tool is actually launched elsewhere in the app
  // (see e.g. ProbeFile): the bundled Windows build
  // is run through Wine explicitly rather than relying on the OS having
  // Wine registered as a binfmt_misc handler for .exe files.

  // AVersionArg is per-tool: mkvpropedit/mkvmerge accept the GNU-style
  // double-dash "--version", but ffprobe's option parser only exits
  // cleanly (code 0) for the single-dash "-version" - "ffprobe --version"
  // still prints the banner but then fails with "Missing argument for
  // option '-version'" and returns a non-zero exit code, which would make
  // ToolRunsOK wrongly discard a perfectly working ffprobe.
  if AWinePrefix <> EmptyStr then
    sOut := RunEx('wine', [AExePath, AVersionArg], iExit)
  else
    sOut := RunEx(AExePath, [AVersionArg], iExit);
  Result := (iExit = 0);
end;

end.
