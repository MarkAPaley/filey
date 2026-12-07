{ Filey - uUtils.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

unit uUtils;
//jcf:format=on

{ ==============================================================================
   Stand-alone, non-RAII utility routines.

   This unit holds every plain (forward-declared) function/procedure that was
   previously bundled into uManagedUtils.pas. Nothing in here is a RAII
   record/class (no Initialize/Finalize operators) - those remain in
   uManagedUtils.pas by design.

   NOTE ON DEPENDENCIES:
   Many routines here use the RAII records in uManagedUtils.pas
   (TSmartStrings, TSmartFileStream, TSmartProcess, TSmartHTTP, ...), so
   this unit uses uManagedUtils (implementation only - none of its types
   appear in this unit's public signatures). uManagedUtils does NOT use this
   unit: the few things it needs (logging, OpPath, FileExists, CombinePath,
   ...) live in uBaseUtils.pas, underneath both. This unit keeps a routine
   of the same name for each of those, which calls the uBaseUtils one, and
   aliases for its variables, so existing callers are unchanged. See
   uBaseUtils' banner comment.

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

{$mode objfpc}{$H+}
{$MODESWITCH ImplicitFunctionSpecialization}
{$INLINE ON}
{$WARN 6018 off : Unreachable code}
{$WARN 6058 off : Call to subroutine "$1" marked as inline is not inlined}
{$WARN 5027 off : Local variable "$1" is assigned but never used}
{$WARN 5024 off : Parameter "$1" not used}
interface

uses
  {$IFDEF UNIX}baseunix,{$ENDIF}
  {$IFDEF WINDOWS}winsock2, Windows, JwaWindows,{$ENDIF}
  Classes, ComCtrls, Controls, DBGrids, Dialogs, Forms, LazLogger,
  LCLType, Masks, StdCtrls, SysUtils, uBaseUtils;

  // =============================================================================
  //  HTML ENTITY TABLE
  // =============================================================================
type
  THTMLEntity = record
    Name: String;
    Value: String;
  end;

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
  TBooleanArray = array of Boolean;
  TIntegerArray = array of Integer;
  // How many jobs (or commands) have finished, of how many. Main thread.
  TParallelProgress = procedure(ADone, ATotal: Integer) of object;
  // Asked now and then on the main thread; True stops RunParallel handing
  // out jobs that haven't started yet.
  TParallelCancelCheck = function: Boolean of object;

  // =============================================================================
  //  OS-DETECTION CONSTANTS
  // =============================================================================
const
  {$IFDEF LINUX}
  DEFAULT_PICTURES_DIR = 'Pictures';
  IS_LINUX = True;
  IS_WINDOWS = False;
  {$ELSE}
  DEFAULT_PICTURES_DIR = 'My Pictures';
  IS_LINUX = False;
  IS_WINDOWS = True;
  {$ENDIF}

const
  {$IFDEF DEBUG}
  IsDebugBuild = True;
  {$ELSE}
  IsDebugBuild = False;
  {$ENDIF}

const
  DirSep: String = DirectorySeparator;
  // Was 255. On Windows, MAX_PATH is 260 (and long-path-aware apps go well
  // past that); on Linux, the real filesystem limit (NAME_MAX/PATH_MAX) is
  // much higher. 4096 matches Linux's PATH_MAX and comfortably covers
  // Windows too - this was never a hard OS ceiling, just too conservative
  // for either platform once counted correctly (see UTF8Length below).
  MAX_PATH_LENGTH = 4096;
  // Bakes case-sensitivity per OS into a constant, so you don't have to
  // remember which OS is which in TMaskList calls.
  OS_CASE_SENSITIVE = IS_LINUX;

  // Characters that are invalid (or reserved) in a Windows file name. Kept
  // as the single source of truth here so FixWinFileName and
  // HasValidFileNameChars can't quietly drift apart from each other.
  cInvalidFileNameChars: set of char =
    ['<', '>', ':', '"', '/', '\', '|', '?', '*', #0..#31, #127];
  // The OpenSSL 3 DLLs, needed for HTTPS on Windows: this build's CPU's
  // pair. filey-src.zip carries both pairs (one filey.res serves every
  // build mode), and OpenSSL names them apart itself, so a win32 and a
  // win64 build sharing %LOCALAPPDATA%\filey each find their own. These
  // are also the first names FPC's openssl unit tries to load; with them
  // missing it falls back to OpenSSL 1.1 and then 1.0's libeay32/ssleay32.
  {$IFDEF CPUI386}
  CRYPTO_DLL_NAME = 'libcrypto-3.dll';
  SSL_DLL_NAME = 'libssl-3.dll';
  {$ELSE}
  CRYPTO_DLL_NAME = 'libcrypto-3-x64.dll';
  SSL_DLL_NAME = 'libssl-3-x64.dll';
  {$ENDIF}
  // Mozilla's trusted root certificates, as one PEM file, for checking
  // HTTPS certificates on Windows (uHTTPTrust). Linux uses the system's.
  CA_BUNDLE_NAME = 'cacert.pem';

var
  // These live in uBaseUtils, which sets them up in its initialization
  // (guaranteed to run before this unit's, and before any form-level code).
  // Declared here too, as aliases (absolute), so the many existing
  // "uUtils.OpPath" references keep working unchanged. See uBaseUtils for
  // what each one means.
  OpPath: UnicodeString absolute uBaseUtils.OpPath;
  CnfgFilePath: UnicodeString absolute uBaseUtils.CnfgFilePath;
  LaunchDir: String absolute uBaseUtils.LaunchDir;
  IsPortable: Boolean absolute uBaseUtils.IsPortable;
  PortableFolder: UnicodeString absolute uBaseUtils.PortableFolder;
  BannerString: String absolute uBaseUtils.BannerString;
  ErrorLogger: TLazLoggerFile absolute uBaseUtils.ErrorLogger;

const
  PORTABLE_INI_NAME = uBaseUtils.PORTABLE_INI_NAME;
  PORTABLE_DATA_DIR_NAME = uBaseUtils.PORTABLE_DATA_DIR_NAME;

  // =============================================================================
  //  FORWARD DECLARATIONS  (alphabetical)
  // =============================================================================

function ASCIIFold(const s: String): String;
function CombinePath(const APath, AFileName: String): String;
// Renames AFileName (and, if present, the same-stem .DBT/.CDX/.FPT
// companion files) aside into OpPath's 'backup' subdirectory, timestamped,
// so whatever's left at AFileName's original path no longer exists.
// Non-interactive and never raises - meant to be called from startup
// paths (before Form1 exists, e.g. TDBFManager.CreateAndOpenDBFs) where
// there's no dialog to show and nothing sensible to retry. Returns True
// if AFileName no longer exists at its original path afterward (whether
// because the rename succeeded, or because AFileName didn't exist to
// begin with); returns False only if AFileName exists and the rename
// failed, which the caller should treat as "still can't safely proceed".
function QuarantineFile(const AFileName: String): Boolean;
function CopyFileForceDir(const aSource, aDest: String): Boolean;

procedure DebugLog(const Msg: String);
function DecodeHTMLEntities(const s: String): String;
function DeleteIfExists(const AFileName: String): Boolean;
function efn(const fn: String): String;
function efnOnly(const fn: String): String;
function ExpandPathName(const Dir: String): String;
function ExtractAfterStr(const sFind, s: String): String;
// True for the exceptions that mean a bug or an exhausted system rather
// than something that can go wrong in normal use: access violations,
// invalid pointers and casts, out of memory, stack overflow, abstract
// calls, failed assertions, range and overflow errors, division by zero.
// A handler that logs a failure and carries on starts with
//   if IsProgrammingError(E) then raise;
// so these reach the LCL's error dialog instead of only error.log, and
// an expected failure (a locked file, a read-only ini, a dropped
// connection) is still handled where it happens.
function IsProgrammingError(E: Exception): Boolean;
// The resolution a video is labelled with ("1080" for 1080p), from the
// width and height ffprobe reports, the way release names, Plex and Kodi
// label it: by class, not stored height. Wide shows are cropped, not
// shrunk - a 2:1 show encoded at full HD is 1920x960, a 2.39:1 film
// 1920x800 - so the width says "1080p" where the height alone said "960p".
// The result is the higher of
//   * the width's class: 3800+ wide 2160, 2500+ 1440, 1900+ 1080, 1260+ 720;
//   * the height, snapped down to a standard height (2160, 1440, 1080, 720,
//     576, 480) when up to 2% above it - encoders pad 1080 to 1088.
// So 1440x1080 (anamorphic HD) is 1080, 1280x960 (4:3) stays 960, and
// 720x576 stays 576. A width that isn't a number leaves AHeight as it is.
function VideoResolutionLabel(const AWidth, AHeight: String): String;
function FileExists(const Path: String): Boolean;
function FixWinFileName(const s: String): String;
function GetDeepestDir(const AFileName: String): String;
function GetToolVer(const AExecutable: String;
  const AVersionArg: String = '--version'): String;
function HasInternetConnection: Boolean;
function GetWineVersion: UnicodeString;
function HasValidFileNameChars(const s: String;
  AllowPathSeparators: Boolean = False): Boolean;
function IfExists(const s: String): String; overload;
function IfExists(const s: String; const v1, v2: variant): String; overload;
function IfThen(const AValue: Boolean): String; overload;
// Bumps (or shrinks, for negative AAmount) the font size of every TControl
// on AForm by AAmount (floor of 8pt), re-adjusts any visible TDBGrid's
// column widths, syncs AStatusBar's font (one point smaller) and AForm's
// own Canvas font, then resizes AForm to fit AToolBar at the new font size.
procedure IncreaseAllFonts(AForm: TCustomForm; AStatusBar: TStatusBar;
  AToolBar: TToolBar; const AAmount: Integer);
procedure InitializeDebugLog(const FileName: String = 'debug.log');
function IsEmptyRecord(const Fields: TStringList): Boolean;

function IsNativeWin32Control(const ACtrl: TWinControl): Boolean;
procedure LogError(const AMessage: String; AException: Exception = nil);
function MessageDlgEx(const AMsg: String; ADlgType: TMsgDlgType;
  AButtons: TMsgDlgButtons; AParent: TForm = nil): TModalResult;

// True if renaming AExisting to ANewName would replace something already
// there - a file, a folder, or a link, even a broken one. On Linux
// rename() replaces a file without asking, so a rename must not go ahead
// when this is True. False when ANewName is AExisting itself under another
// spelling: a rename that only changes letter case, on Windows or on a
// case-insensitive mount (FAT, exFAT, NTFS).
function RenameWouldReplace(const AExisting, ANewName: String): Boolean;

procedure NoOp;
function ns(const AValue: Integer): String; inline; overload;
function ns(const AValue: int64): String; inline; overload;
function ns(const AValue: double; const ADecimals: Integer = 2): String;
  inline; overload;
function PosInsensitive(const SubStr, s: String): Integer;
// Decodes AFileName from disk as Windows-1252 (not UTF-8) and appends each
// line, converted to UTF-8, onto CSVLines - clearing it first. Windows-1252
// is what epguides.com's allshows.txt is actually encoded in.
function ProcessCP1252CSV(CSVLines: TStrings;
  const AFileName: String): TStrings;
function RemoveAllSpacesAndDots(const s: String): String;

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
procedure SafeClearGridColumns(Grid: TDBGrid);
function SafeCopy(const Source: String; StartPos, Length: Integer): String;
function SafeExpandFilename(const FileName: String): String;
// Focuses AControl only if it is non-nil, focusable (CanFocus), and actually
// on-screen (Showing) - e.g. not sitting on an inactive TPageControl tab.
// Silently does nothing otherwise; never raises.
procedure SafeSetFocus(AControl: TControl);

function sb(const s: String): String; overload;
function sb(const Args: array of const): String; overload;
// Local-accumulator variant: appends into the caller's own String var, in
// place, so there is no shared state at all - no reentrancy hazard, no
// thread-safety caveat, nothing to clear between uses.
procedure sb(var Accum: String; const s: String); overload;
procedure sb(var Accum: String; const Args: array of const); overload;
procedure SetAllCursors(const CursorConstant: Integer);
procedure SetReadOnly(AObject: TObject; AValue: Boolean);
function ShowMessage(const AMessage: String; const bIsHidden: Boolean;
  const ADialogID: String = ''): Boolean; overload;
function StripNonAlphaNum(const s: String): String;
procedure SwapString(var a, b: String);
procedure ToggleBoolean(AObject: TObject;
  const APropName: String = 'ReadOnly');
function ToolBarWidthSize(const AToolBar: TToolBar): Integer;
function ToolRunsOK(const AWinePrefix, AExePath: String;
  const AVersionArg: String = '--version'): Boolean;
function UTF8ContainsText(const AText, ASubText: String): Boolean;
function UTF8ProperCase(const AText: String;
  const AWordDelims: TSysCharSet): String;
function VarRecToVariant(const AVarRec: TVarRec): variant;

//jcf:format=on

// =============================================================================
implementation

// =============================================================================

uses
  Character, db, FileUtil, Graphics, LazFileUtils, LazUTF8,
  LConvEncoding, Math, Process, StrUtils, SynEdit, TypInfo,
  Variants, uManagedUtils, uStrings, URIParser; //, ZStream {for clmax};

// Private to this unit, and used above their bodies.
function FindHTMLEntity(const AName: String): String; forward;
function IsReservedFileName(const AFileName: String): Boolean; forward;
function ReplAllCI(const s, OldVal: String; const NewVal: String = ''): String;
  forward;

const
  // Compile-time constant table: built once by the compiler into the data
  // segment, not the heap, so there's no SetLength/Add loop to run at
  // startup and nothing for multiple threads to race over or free.
  HTML_ENTITIES: array[0..85] of THTMLEntity = (
    // Core XML/HTML entities
    (Name: 'amp'; Value: '&'),
    (Name: 'lt'; Value: '<'),
    (Name: 'gt'; Value: '>'),
    (Name: 'quot'; Value: '"'),
    (Name: 'apos'; Value: ''''),
    (Name: 'nbsp'; Value: ' '),
    // Latin Extended
    (Name: 'Agrave'; Value: 'À'), (Name: 'agrave'; Value: 'à'),
    (Name: 'Aacute'; Value: 'Á'), (Name: 'aacute'; Value: 'á'),
    (Name: 'Acirc'; Value: 'Â'), (Name: 'acirc'; Value: 'â'),
    (Name: 'Atilde'; Value: 'Ã'), (Name: 'atilde'; Value: 'ã'),
    (Name: 'Auml'; Value: 'Ä'), (Name: 'auml'; Value: 'ä'),
    (Name: 'Aring'; Value: 'Å'), (Name: 'aring'; Value: 'å'),
    (Name: 'AElig'; Value: 'Æ'), (Name: 'aelig'; Value: 'æ'),
    (Name: 'Egrave'; Value: 'È'), (Name: 'egrave'; Value: 'è'),
    (Name: 'Eacute'; Value: 'É'), (Name: 'eacute'; Value: 'é'),
    (Name: 'Ecirc'; Value: 'Ê'), (Name: 'ecirc'; Value: 'ê'),
    (Name: 'Euml'; Value: 'Ë'), (Name: 'euml'; Value: 'ë'),
    (Name: 'Igrave'; Value: 'Ì'), (Name: 'igrave'; Value: 'ì'),
    (Name: 'Iacute'; Value: 'Í'), (Name: 'iacute'; Value: 'í'),
    (Name: 'Icirc'; Value: 'Î'), (Name: 'icirc'; Value: 'î'),
    (Name: 'Iuml'; Value: 'Ï'), (Name: 'iuml'; Value: 'ï'),
    (Name: 'Ocirc'; Value: 'Ô'), (Name: 'ocirc'; Value: 'ô'),
    (Name: 'Otilde'; Value: 'Õ'), (Name: 'otilde'; Value: 'õ'),
    (Name: 'Ouml'; Value: 'Ö'), (Name: 'ouml'; Value: 'ö'),
    (Name: 'Ugrave'; Value: 'Ù'), (Name: 'ugrave'; Value: 'ù'),
    (Name: 'Uacute'; Value: 'Ú'), (Name: 'uacute'; Value: 'ú'),
    (Name: 'Ucirc'; Value: 'Û'), (Name: 'ucirc'; Value: 'û'),
    (Name: 'Uuml'; Value: 'Ü'), (Name: 'uuml'; Value: 'ü'),
    (Name: 'Ccedil'; Value: 'Ç'), (Name: 'ccedil'; Value: 'ç'),
    (Name: 'szlig'; Value: 'ß'),
    (Name: 'yacute'; Value: 'ý'), (Name: 'yuml'; Value: 'ÿ'),
    (Name: 'iexcl'; Value: '¡'), (Name: 'iquest'; Value: '¿'),
    // Typographic punctuation
    (Name: 'mdash'; Value: '—'),
    (Name: 'ndash'; Value: '–'),
    (Name: 'lsquo'; Value: #$E2#$80#$98),
    (Name: 'rsquo'; Value: #$E2#$80#$99),
    (Name: 'ldquo'; Value: #$E2#$80#$9C),
    (Name: 'rdquo'; Value: #$E2#$80#$9D),
    (Name: 'hellip'; Value: '…'),
    (Name: 'laquo'; Value: '«'),
    (Name: 'raquo'; Value: '»'),
    (Name: 'bull'; Value: '•'),
    (Name: 'dagger'; Value: '†'),
    (Name: 'Dagger'; Value: '‡'),
    // Symbols
    (Name: 'copy'; Value: '©'),
    (Name: 'reg'; Value: '®'),
    (Name: 'trade'; Value: '™'),
    (Name: 'euro'; Value: '€'),
    (Name: 'pound'; Value: '£'),
    (Name: 'yen'; Value: '¥'),
    (Name: 'cent'; Value: '¢'),
    (Name: 'deg'; Value: '°'),
    (Name: 'plusmn'; Value: '±'),
    (Name: 'frac12'; Value: '½'),
    (Name: 'frac14'; Value: '¼'),
    (Name: 'frac34'; Value: '¾'),
    (Name: 'times'; Value: '×'),
    (Name: 'divide'; Value: '÷'),
    (Name: 'para'; Value: '¶'),
    (Name: 'sect'; Value: '§'),
    (Name: 'middot'; Value: '·')
    );


generic procedure GenericSwap<T>(var Left, Right: T);
var
  Temp: T;
begin
  Temp := Left;
  Left := Right;
  Right := Temp;
end;

function ASCIIFold(const s: String): String;
begin
  Result := uBaseUtils.ASCIIFold(s);
end;

function BackupFileForWrite(const FileName: String): Integer;
const
  //DefaultBackupAddExt = 'bak';
  MaxCounter = 9;
var
  AText, BackupDir, BackupFileName, CounterFileName: String;
  i: Integer = 0;
begin
  Result := 0;
  // The backup directory was never created, so even a correct CopyFile
  // would have failed on a clean install.
  BackupDir := CombinePath(OpPath, 'backup');
  if not ForceDirectories(BackupDir) then
  begin
    LogError('BackupFileForWrite: could not create ' + BackupDir);
    Exit(mrAbort);
  end;
  BackupFileName := CombinePath(BackupDir, efn(FileName)) + ';';
  // rename all backup files (increase number)
  i := 1;
  while FileExists(BackupFileName + ns(i)) and (i <= MaxCounter) do Inc(i);
  if i > MaxCounter then
  begin
    Dec(i);
    CounterFileName := BackupFileName + IntToStr(MaxCounter);
    // remove old backup file
    repeat
      if FileExists(CounterFileName) then if not DeleteFile(CounterFileName) then
        begin
          AText := Format(rsCannotRemoveOldBackup,
            [CounterFileName]);
          Result := MessageDlgEx(AText, mtError, [mbAbort, mbRetry, mbIgnore]);
          if Result = mrAbort then Exit;
          if Result = mrIgnore then Result := mrOk;
        end;
    until Result <> mrRetry;
  end;
  // rename all old backup files
  Dec(i);
  while i >= 1 do
  begin
    repeat
      if not RenameFile(BackupFileName + ns(i), BackupFileName +
        ns(i + 1)) then
      begin
        AText := Format(rsCannotRenameFile,
          [BackupFileName + IntToStr(i), BackupFileName +
          IntToStr(i + 1)]);
        Result := MessageDlgEx(AText, mtError, [mbAbort, mbRetry, mbIgnore]);
        if Result = mrAbort then Exit;
        if Result = mrIgnore then Result := mrOk;
      end;
    until Result <> mrRetry;
    Dec(i);
  end;
  // Was "BackupFileName := BackupFileName + '1';" - which computed the new
  // name and then threw it away. CounterFileName is only assigned inside
  // the rare "9 backups already exist" branch above, so on the normal path
  // this called CopyFile(FileName, ''), which failed, which popped an
  // Abort/Retry/Ignore dialog on every single backup attempt.
  CounterFileName := BackupFileName + '1';
  repeat
    if not CopyFile(FileName, CounterFileName) then
    begin
      AText := Format(rsCannotBackupFile,
        [FileName, CounterFileName]);
      Result := MessageDlgEx(AText, mtError, [mbAbort, mbRetry, mbIgnore]);
      if Result = mrAbort then Exit;
      if Result = mrIgnore then Result := mrOk;
    end
    else
      Result := mrOk;
  until Result <> mrRetry;
end;

//jcf:format=on

function QuarantineFile(const AFileName: String): Boolean;
const
  // Every file a dBase table can be spread across, keyed by extension.
  // Only .DBF's companions are handled here (not, say, an .NDX/.MDX -
  // this app's tables use TDbf's native index format, not those) - see
  // uDBFManager.ConfigureDbfDefaults for the Version/TableLevel this app
  // writes, which is what determines which companion files can exist.
  Companions: array[0..2] of String = ('.DBT', '.CDX', '.FPT');
var
  BackupDir, Companion, Dest, Stamp: String;
  i: Integer;

// Moves ASource into BackupDir under the same base name plus Stamp, if
// ASource exists. Logs and returns False only on an actual failed
// rename of a file that does exist - a missing companion file (the
// common case; most tables don't have a .DBT/.CDX/.FPT at all) is not
// a failure.
  function QuarantineOne(const aSource: String): Boolean;
  begin
    Result := True;
    if not FileExists(aSource) then Exit;
    Dest := CombinePath(BackupDir, efn(ChangeFileExt(aSource, '')) +
      '_' + Stamp + ExtractFileExt(aSource));
    if not RenameFile(aSource, Dest) then
    begin
      LogError('QuarantineFile: could not rename "' + aSource +
        '" to "' + Dest + '"');
      Result := False;
    end;
  end;

begin
  Result := True;
  if not FileExists(AFileName) then Exit; // Nothing to quarantine.
  BackupDir := CombinePath(OpPath, 'backup');
  if not ForceDirectories(BackupDir) then
  begin
    LogError('QuarantineFile: could not create ' + BackupDir);
    Exit(False);
  end;
  // One timestamp shared by AFileName and all its companions, so a
  // .DBF/.DBT/.CDX/.FPT quarantined together are easy to identify as
  // having come from the same event, and so two tables quarantined in
  // the same call to CreateAndOpenDBFs don't collide on name.
  Stamp := FormatDateTime('YYYYMMDD_hhnnss', Now);
  if not QuarantineOne(AFileName) then Exit(False);
  for i := 0 to High(Companions) do
  begin
    Companion := ChangeFileExt(AFileName, Companions[i]);
    if not QuarantineOne(Companion) then Result := False;
    // Deliberately keeps going rather than Exit(False) here - AFileName
    // itself is already safely out of the way by this point, which is
    // the part that actually unblocks CreateAndOpenDBFs; a companion
    // file left behind gets logged above but shouldn't stop the table
    // from being recreated.
  end;
end;

function CombinePath(const APath, AFileName: String): String;
begin
  Result := uBaseUtils.CombinePath(APath, AFileName);
end;

//jcf:format=on
function ContainsText(const AText, ASubText: String): Boolean;
begin
  Result := UTF8ContainsText(AText, ASubText);
end;

function UTF8ContainsText(const AText, ASubText: String): Boolean;
begin
  Result := uBaseUtils.UTF8ContainsText(AText, ASubText);
end;

function UTF8ProperCase(const AText: String;
  const AWordDelims: TSysCharSet): String;
begin
  Result := uBaseUtils.UTF8ProperCase(AText, AWordDelims);
end;

function CopyFileForceDir(const aSource, aDest: String): Boolean;
var
  APath: String = '';
begin
  Result := False;
  APath := ExtractFilePath(SafeExpandFilename(aDest));
  // ensure that Destination Path actually exists
  if not DirectoryExists(APath) then ForceDirectories(APath);
  Result := CopyFile(aSource, aDest, True, True);
end;

procedure DebugLog(const Msg: String);
begin
  uBaseUtils.DebugLog(Msg);
end;

function DecodeHTMLEntity(const AEntity: String): String;
  // AEntity : the text between & and ;  e.g. 'amp', 'Auml', '#196', '#xC4'
  // Returns : the decoded UTF-8 string, or '' if unrecognised.
  //           Returning '' signals DecodeHTMLEntities to preserve the original &...;
var
  CodePoint: cardinal = 0;
  IntVal: Integer = 0;
  HexStr: String = '';
begin
  Result := '';
  if AEntity.IsEmpty then Exit;

  if AEntity[1] = '#' then
  begin
    if (Length(AEntity) > 2) and (UpCase(AEntity[2]) = 'X') then
    begin
      // Hex form: &#xC4;  &#x1D11E;
      HexStr := '$' + Copy(AEntity, 3, MaxInt);
      if not TryStrToInt(HexStr, IntVal) then Exit;
    end
    else
    begin
      // Decimal form: &#196;  &#8212;
      if not TryStrToInt(Copy(AEntity, 2, MaxInt), IntVal) then Exit;
    end;

    CodePoint := cardinal(IntVal);

    // Reject surrogates (U+D800-U+DFFF) and above U+10FFFF
    if (CodePoint > $10FFFF) or ((CodePoint >= $D800) and
      (CodePoint <= $DFFF)) then Exit;

    Result := UnicodeToUTF8(CodePoint);
  end
  else
    // Named entity: O(n) scan of const array
    Result := FindHTMLEntity(AEntity);
end;

function DecodeHTMLEntities(const s: String): String;
  // Decodes all HTML entities in S (named, decimal, and hex numeric forms).
  // Unknown entities such as &foo; are preserved verbatim.
var
  i: Integer = 1;
  EntityStart: Integer = 0;
  SemiPos: Integer = 0;
  Decoded: String = '';
begin
  if s.IsEmpty or (Pos('&', s) = 0) then Exit(s);
  Result := '';
  while i <= Length(s) do
  begin
    if s[i] <> '&' then
    begin
      Result := Result + s[i];
      Inc(i);
      Continue;
    end;

    // Ampersand found – scan ahead for closing semicolon.
    // Cap the scan at 12 chars to handle the longest named entity
    // ('thetasym' = 8 chars) while guarding against bare '&' in filenames.
    EntityStart := i;
    SemiPos := 0;
    i := EntityStart + 1;

    while (i <= Length(s)) and (i <= EntityStart + 12) and (s[i] <> ';') do
      Inc(i);

    if (i <= Length(s)) and (s[i] = ';') then SemiPos := i;

    if SemiPos > 0 then
    begin
      Decoded := DecodeHTMLEntity(
        Copy(s, EntityStart + 1, SemiPos - EntityStart - 1));

      if Decoded.IsNotEmpty then
      begin
        Result := Result + Decoded;
        i := SemiPos + 1;
        Continue;
      end;
    end;

    // No valid entity: emit literal '&' and resume after it
    Result := Result + '&';
    i := EntityStart + 1;
  end;
end;

function DeleteIfExists(const AFileName: String): Boolean;
begin
  Result := uBaseUtils.DeleteIfExists(AFileName);
end;

function IsProgrammingError(E: Exception): Boolean;
begin
  Result := (E is EAccessViolation) or (E is EInvalidPointer) or
    (E is EOutOfMemory) or (E is EStackOverflow) or (E is EAbstractError) or
    (E is EAssertionFailed) or (E is EInvalidCast) or (E is ERangeError) or
    (E is EIntOverflow) or (E is EDivByZero) or (E is EZeroDivide);
end;

function VideoResolutionLabel(const AWidth, AHeight: String): String;
const
  cHeights: array[0..5] of Integer = (2160, 1440, 1080, 720, 576, 480);
var
  iWidth, iHeight, iClass, iStd: Integer;
begin
  Result := AHeight;
  iWidth := StrToIntDef(Trim(AWidth), 0);
  iHeight := StrToIntDef(Trim(AHeight), 0);
  if (iWidth <= 0) and (iHeight <= 0) then Exit;
  if iWidth >= 3800 then iClass := 2160
  else if iWidth >= 2500 then iClass := 1440
  else if iWidth >= 1900 then iClass := 1080
  else if iWidth >= 1260 then iClass := 720
  else iClass := 0;
  for iStd in cHeights do
    if (iHeight >= iStd) and (iHeight <= iStd + iStd div 50) then
    begin
      iHeight := iStd;
      Break;
    end;
  if iClass > iHeight then Result := IntToStr(iClass)
  else if iHeight > 0 then Result := IntToStr(iHeight);
end;

function ExtractAfterStr(const sFind, s: String): String;
var
  k, StartPos: Integer;
  tmp: String;
begin
  Result := '';
  if (sFind = '') or (s = '') then Exit;
  k := UTF8Pos(sFind, s);
  if k = 0 then Exit;
  tmp := UTF8Copy(s, k + UTF8Length(sFind), MaxInt);
  StartPos := 1;
  Result := ExtractSubStr(tmp, StartPos, [#10, #13]);
end;

function efn(const fn: String): String;
begin
  Result := uBaseUtils.efn(fn);
end;

function efnOnly(const fn: String): String;
begin
  Result := uBaseUtils.efnOnly(fn);
end;

// AOnProgress (optional) is raised with 0..100 as the entry decompresses,
// measured against that entry's own uncompressed size.
function ExpandPathName(const Dir: String): String;
begin
  Result := AppendPathDelim(SafeExpandFilename(Dir));
end;

function FileExists(const Path: String): Boolean;
begin
  Result := uBaseUtils.FileExists(Path);
end;

procedure FindFilesWithMaskList(AList: TStrings; const APath: String;
  AMaskList: TMaskList);
var
  SR: TSearchRec;
  sDir: String;
begin
  sDir := AppendPathDelim(APath);
  if SysUtils.FindFirst(CombinePath(sDir, '*'), faAnyFile, SR) = 0 then try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then
        FindFilesWithMaskList(AList, CombinePath(sDir, SR.Name), AMaskList)
      else
      if AMaskList.Matches(SR.Name) then AList.Add(CombinePath(sDir, SR.Name));
    until SysUtils.FindNext(SR) <> 0;
  finally
    SysUtils.FindClose(SR);
  end;
end;

function FindHTMLEntity(const AName: String): String;
var
  i: Integer = 0;
begin
  Result := '';
  for i := Low(HTML_ENTITIES) to High(HTML_ENTITIES) do
    if HTML_ENTITIES[i].Name = AName then
    begin
      Result := HTML_ENTITIES[i].Value;
      Exit;
    end;
end;

function FixWinFileName(const s: String): String;
const
  // Only real directory separators split off a path here. This used to be
  // Trim(ExtractFileName(s)), but in a Windows build ExtractFileName also
  // splits at ':' (AllowDriveSeparators), so a name built from a title
  // such as "Star Trek: Strange New Worlds.S04E01..." lost everything up to
  // and including the colon - Windows and Wine only, never Linux. Both
  // separators are ASCII, so the byte-wise LastDelimiter is UTF-8 safe.
  {$IFDEF WINDOWS}
  cPathDelims = '\/';
  {$ELSE}
  cPathDelims = '/';
  {$ENDIF}
var
  i: Integer;
begin
  Result := '';
  if s = '' then Exit('unnamed_file');
  try
    // Step 1 & 2: Isolate the name (path stripped, ':' kept for step 4)
    Result := Trim(Copy(s, LastDelimiter(cPathDelims, s) + 1, MaxInt));
    if Result = '' then Exit('unnamed_file');
    // Step 4: Single-pass character replacement
    // This is very fast because it modifies the string "in place"
    UniqueString(Result);
    // Ensures we aren't modifying a shared string reference
    for i := 1 to Length(Result) do if Result[i] in cInvalidFileNameChars then
        Result[i] := '_';
    // Step 5 & 6: Clean up underscores
    // Using TrimSet to remove leading/trailing underscores
    Result := TrimSet(Result, [' ', '_']);
    // Handle consecutive underscores efficiently
    // This is the only place where StringReplace is needed
    while Pos('__', Result) > 0 do Result := ReplAllCI(Result, '__', '_');
    // Step 7: Windows reserved device names (CON, NUL, COM1...), which
    // stay reserved whatever follows the FIRST dot: "Con.S01E01.mkv" is as
    // unusable as "CON". The list used to live here too, checked against
    // ChangeFileExt (which strips only the LAST extension), so names like
    // that got through. IsReservedFileName is the one list now, and is
    // already False on Linux, so no IFDEF is needed here.
    if IsReservedFileName(Result) then Result := 'safe_' + Result;
    // Step 8: FS Limit (250 characters, not bytes - LeftStr/Length here
    // would cut by byte count and could split a multi-byte character in
    // half, leaving malformed UTF-8 at the end of the saved filename)
    if UTF8Length(Result) > 250 then Result := UTF8Copy(Result, 1, 250);
    if Result = '' then Result := 'unnamed_file';
  except
    on E: Exception do
    begin
      LogError('Error in FixWinFileName', E);
      Result := 'error_file';
    end;
  end;
end;

function GetDeepestDir(const AFileName: String): String;
begin
  Result := ExtractFileName(ExtractFileDir(AFileName));
end;

function GetSubDirs(const APath: String): TStringList;
var
  SR: TSearchRec;
  SearchPath, FullPath: String;
  List, SubDirs: TSmartStrings;
begin
  SearchPath := CombinePath(APath, '*');
  if FindFirst(SearchPath, faDirectory, SR) <> 0 then
  begin
    // List.Value creates the (empty) list on first access. Without it,
    // TakeValue handed back nil for a folder that couldn't be searched,
    // where every other path returns a list the caller owns and frees.
    List.Value.Clear;
    Exit(List.TakeValue);
  end;
  try
    repeat
      if (SR.Attr and faDirectory <> 0) and (SR.Name <> '.') and
        (SR.Name <> '..') then
      begin
        FullPath := CombinePath(APath, SR.Name);
        List.Value.Add(FullPath);
        SubDirs.SetValue(GetSubDirs(FullPath));
        List.Value.AddStrings(SubDirs.Value);
      end;
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  Result := List.TakeValue;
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

function GetWineVersion: UnicodeString;
  {$IFDEF WINDOWS}
  // NOTE: Do not change AnsiString/PAnsiChar to UnicodeString/PWideChar in this
  // function. wine_get_version/wine_get_build_id are C functions (char* return),
  // not Windows API calls -- there is no wide-char variant. AnsiString is the
  // correct narrow-string receiver; the UnicodeString(...) cast at the end is
  // where codepage-aware conversion into Filey's normal string type happens.
type
  TWineGetVersion = function: pansichar; cdecl;
  TWineGetBuildId = function: pansichar; cdecl;
var
  NtDllHandle: HMODULE;
  WineGetVersion: TWineGetVersion;
  WineGetBuildId: TWineGetBuildId;
  VersionStr, BuildStr: ansistring;
  {$ENDIF}
begin
  Result := '';
  {$IFDEF WINDOWS}
  NtDllHandle := GetModuleHandleW('ntdll.dll');
  if NtDllHandle = 0 then Exit;
  Pointer(WineGetVersion) := GetProcAddress(NtDllHandle, 'wine_get_version');
  if not Assigned(WineGetVersion) then Exit;
  VersionStr := WineGetVersion();
  BuildStr := '';
  Pointer(WineGetBuildId) := GetProcAddress(NtDllHandle, 'wine_get_build_id');
  if Assigned(WineGetBuildId) then BuildStr := WineGetBuildId();
  Result := UnicodeString(IfThen(BuildStr <> '', BuildStr, VersionStr));
  {$ENDIF}
end;

function HasInternetConnection: Boolean;
begin
  Result := TSmartHTTP.Available;
end;

function HasValidFileNameChars(const s: String;
  AllowPathSeparators: Boolean): Boolean;
var
  c: char;
begin
  Result := False;
  if s = '' then Exit;
  for c in s do
  begin
    if AllowPathSeparators and (c in ['/', '\']) then Continue;
    if c in cInvalidFileNameChars then Exit;
  end;
  Result := True;
end;

function IfExists(const s: String): String; overload;
begin
  Result := IfThen(FileExists(s));
end;

function IfExists(const s: String; const v1, v2: variant): String; overload;
begin
  Result := IfThen(FileExists(s), VarToStr(v1), VarToStr(v2));
end;

function IfThen(const AValue: Boolean): String;
begin
  if AValue then Result := 'True'
  else Result := 'False';
end;

procedure IncreaseAllFonts(AForm: TCustomForm; AStatusBar: TStatusBar;
  AToolBar: TToolBar; const AAmount: Integer);
var
  k: Integer = 0;
  v: Integer = 0;
begin
  v := Max(AForm.Canvas.Font.Size + AAmount, 8);
  for k := 0 to AForm.ComponentCount - 1 do
  begin
    if AForm.Components[k] is TControl then
      TControl(AForm.Components[k]).Font.Size := v;
    if (AForm.Components[k] is TDBGrid) and
      TDBGrid(AForm.Components[k]).Showing then
      TDBGrid(AForm.Components[k]).AutoAdjustColumns;
  end;
  AStatusBar.Canvas.Font.Size := v - 1;
  AForm.Canvas.Font.Size := v;
  AForm.Width := ToolBarWidthSize(AToolBar);
end;

function IsDirectoryEmpty(const directory: String): Boolean;
var
  SearchPath: String;
  SearchRec: TSearchRec;
  FindResult: LongInt;
begin
  if not DirectoryExists(directory) then
    raise Exception.CreateFmt(
      'IsDirectoryEmpty: directory does not exist: "%s"', [directory]);
  SearchPath := CombinePath(directory, AllFilesMask);
  SearchRec := Default(TSearchRec);
  FindResult := SysUtils.FindFirst(SearchPath, faAnyFile, SearchRec);
  try
    if FindResult <> 0 then
      raise Exception.CreateFmt(
        'IsDirectoryEmpty: could not read directory (error %d): "%s"',
        [FindResult, directory]);
    Result := True;
    repeat
      if (SearchRec.Name <> '.') and (SearchRec.Name <> '..') then Exit(False);
    until SysUtils.FindNext(SearchRec) <> 0;
  finally
    SysUtils.FindClose(SearchRec);
  end;
end;

function IsEmptyRecord(const Fields: TStringList): Boolean;
var
  s: String;
begin
  Result := True;
  for s in Fields do if s.IsNotBlank then Exit(False);
end;

procedure InitializeDebugLog(const FileName: String = 'debug.log');
begin
  uBaseUtils.InitializeDebugLog(FileName);
end;

function IsNativeWin32Control(const ACtrl: TWinControl): Boolean;
begin
  {$IFDEF WINDOWS}
  Result := (ACtrl is TCustomButton) or (ACtrl is TToolBar) or
    (ACtrl is TCustomEdit) or (ACtrl is TCustomComboBox) or
    (ACtrl is TCustomListBox) or (ACtrl is TCustomCheckBox) or
    (ACtrl is TCustomTabControl) or (ACtrl is TCustomProgressBar) or
    (ACtrl is TStatusBar);
  {$ELSE}
Result := False;
  {$ENDIF}
end;

function IsReservedFileName(const AFileName: String): Boolean;
var
  UName: String;
  DotPos: Integer;
begin
  Result := False;
  {$IFDEF WINDOWS}
  { 1. Prepare the name: Trim and Uppercase} UName :=
    UTF8UpperCase(ChangeFileExt(Trim(AFileName), ''));
  { 2. Windows quirk: CON.txt or CON.long.extension are all reserved.}
  { We find the FIRST dot and treat everything before it as the filename.}
  DotPos :=
    Pos('.', UName);
  if DotPos > 0 then UName := Copy(UName, 1, DotPos - 1);
  { 3. Check 3-character reserved names}
  { Order: NUL first (most common), then CON, AUX, PRN}
  if (Length(UName) = 3) then
  begin
    if IndexStr(UName, ['NUL', 'CON', 'AUX', 'PRN']) > -1 then Exit(True);
  end;
  { 4. Check numbered devices: COM1-9 and LPT1-9}
  { These are 4 characters long (e.g., 'COM1')} if (Length(UName) = 4) then
  begin
    if (Copy(UName, 1, 3) = 'COM') or (Copy(UName, 1, 3) = 'LPT') then
      if UName[4] in ['1'..'9'] then Exit(True);
  end;
  {$ENDIF}
  {$IFNDEF WINDOWS}
  // Unix systems generally only reserve the full path to the null device.
  // Filenames like "CON" or "NUL" are perfectly legal in Linux/macOS.
    if AFileName = '/dev/null' then Exit(True);
  {$ENDIF}
end;

procedure LogError(const AMessage: String; AException: Exception = nil);
begin
  uBaseUtils.LogError(AMessage, AException);
end;

function MessageDlgEx(const AMsg: String; ADlgType: TMsgDlgType;
  AButtons: TMsgDlgButtons; AParent: TForm = nil): TModalResult;
var
  MsgFrm: TSmartForm;
  WA: TRect;
begin
  if AParent = nil then AParent := Application.MainForm;
  MsgFrm.SetValue(CreateMessageDialog(AMsg, ADlgType, AButtons));
  MsgFrm.Value.Position := poDefaultSizeOnly;
  MsgFrm.Value.FormStyle := fsSystemStayOnTop;
  // Application.MainForm is nil during startup (anything TForm1.Create or
  // FormCreate runs happens before it exists),
  // during shutdown, and from any non-main-form context. Centring on it
  // there was a straight access violation. Fall back to the work area.
  if Assigned(AParent) then
  begin
    MsgFrm.Value.Left :=
      AParent.Left + (AParent.Width - MsgFrm.Value.Width) div 2;
    MsgFrm.Value.Top :=
      AParent.Top + (AParent.Height - MsgFrm.Value.Height) div 2;
  end
  else
  begin
    WA := Screen.WorkAreaRect;
    MsgFrm.Value.Left :=
      WA.Left + ((WA.Right - WA.Left) - MsgFrm.Value.Width) div 2;
    MsgFrm.Value.Top :=
      WA.Top + ((WA.Bottom - WA.Top) - MsgFrm.Value.Height) div 2;
  end;
  Result := MsgFrm.Value.ShowModal;
end;

procedure NoOp; /// eliminate JCF warnings about missing Else in case stmt
begin
  //asm NOP end; //No Assembly Language needed here, just: begin end
end;

function ns(const AValue: Integer): String; inline;
begin
  Result := IntToStr(AValue);
end;

function ns(const AValue: int64): String; inline;
begin
  Result := IntToStr(AValue);
end;

function ns(const AValue: double; const ADecimals: Integer = 2): String;
  inline;
begin
  Result := FormatFloat('0.' + StringOfChar('0', ADecimals), AValue);
end;

function PosInsensitive(const SubStr, s: String): Integer;
begin //a bit slower, but Unicode foreign language support
  if SubStr.IsEmpty then Exit(0);
  Result := UTF8Pos(UTF8LowerCase(SubStr), UTF8LowerCase(s));
end;

function ProcessCP1252CSV(CSVLines: TStrings;
  const AFileName: String): TStrings;
var
  SmartStream: TSmartMemoryStream;
  FileStream: TMemoryStream;
  Line: rawbytestring;
  CurrentPos, StartPos: int64;
  p: pbyte;
begin
  Result := Default(TStrings);
  Line := Default(rawbytestring);
  if not FileExists(AFileName) then Exit;
  CSVLines.Clear; // never accumulate onto a caller's existing lines
  FileStream := SmartStream.Value;
  FileStream.LoadFromFile(AFileName);
  p := FileStream.Memory;
  CurrentPos := 0;
  StartPos := 0;
  while CurrentPos < FileStream.Size do
  begin
    // Check for Line Feed (#10) or Carriage Return (#13)
    if (p[CurrentPos] = 10) or (p[CurrentPos] = 13) then
    begin
      if CurrentPos > StartPos then
      begin
        // Extract the segment
        SetLength(Line, CurrentPos - StartPos);
        Move(p[StartPos], Line[1], CurrentPos - StartPos);
        // Force the compiler to treat this as CP1252
        SetCodePage(Line, 1252, False);
        // Logic for processing the CSV line goes here}{WriteLn('Processed Line: ', Line);}
        CSVLines.Add(CP1252ToUTF8(Line));
      end;
      // Skip the CR/LF characters
      if (CurrentPos + 1 < FileStream.Size) and
        (p[CurrentPos] = 13) and (p[CurrentPos + 1] = 10) then Inc(CurrentPos);
      // Skip the second half of CRLF
      Inc(CurrentPos);
      StartPos := CurrentPos;
    end
    else
      Inc(CurrentPos);
  end;
  // Handle the last line if it doesn't end with a newline
  if StartPos < FileStream.Size then
  begin
    SetLength(Line, FileStream.Size - StartPos);
    Move(p[StartPos], Line[1], FileStream.Size - StartPos);
    SetCodePage(Line, 1252, False);
    //DebugLog('Last Line: ', Line);
    CSVLines.Add(CP1252ToUTF8(Line));
  end;
  Result := CSVLines;
end;

function RenameWouldReplace(const AExisting, ANewName: String): Boolean;
{$IFDEF UNIX}
var
  StExisting, StNew: Stat;
begin
  StExisting := Default(Stat);
  StNew := Default(Stat);
  // lstat, not FileExists: a broken symlink is not a file to FileExists,
  // but rename() would still replace it.
  if FpLstat(ANewName, StNew) <> 0 then Exit(False);
  // The same device and inode: the one file, reached by a spelling a
  // case-insensitive file system treats as the same.
  if FpLstat(AExisting, StExisting) = 0 then
    Result := (StExisting.st_dev <> StNew.st_dev) or
      (StExisting.st_ino <> StNew.st_ino)
  else
    Result := True;
end;
{$ELSE}
begin
  if not (FileExists(ANewName) or DirectoryExists(ANewName)) then
    Exit(False);
  // Windows file names ignore case.
  Result := not SameText(ExpandFileName(AExisting),
    ExpandFileName(ANewName));
end;
{$ENDIF}

function RemoveAllSpacesAndDots(const s: String): String;
begin
  Result := ReplAllCI(ReplAllCI(s, '.', ''), ' ', '');
end;

//Case Insensitive
function ReplAllCI(const s, OldVal: String; const NewVal: String = ''): String;
  inline;
begin
  Result := StringReplace(s, OldVal, NewVal, [rfReplaceAll, rfIgnoreCase]);
end;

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
  Result := InterLockedIncrement(Next) - 1;
  if Result >= Count then Result := -1;
end;

procedure TParallelRun.RunJob(AIndex: Integer);
begin
  try
    Job(AIndex);
  except
    on E: Exception do Errors[AIndex] := E.ClassName + ': ' + E.Message;
  end;
  InterLockedIncrement(Done);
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

procedure SafeClearGridColumns(Grid: TDBGrid);
begin
  if not Assigned(Grid) then Exit;
  // REALLY IMPORTANT: AutoFillColumns MUST be False here. With it True,
  // Clear's internal notify triggers the grid's own auto-column-generation
  // from DataSource's field list *synchronously* - producing columns that
  // are not yet fully font/handle-initialized - before the caller's own
  // explicit Add loop ever runs. On Wine this fed an under-initialized
  // TColumn into font inheritance and raised "Cannot assign a Nil to a
  // TFont" inside Grid.Columns.Add. Linux tolerated the same sequence
  // silently. If anyone (including future you) ever ticks AutoFillColumns
  // back on for any of these grids in the IDE, this centralizes the fix so
  // it only needs fixing once, not once per SetupDb* procedure.
  Grid.AutoFillColumns := False;
  Grid.Columns.Clear;
end;

function SafeCopy(const Source: String; StartPos, Length: Integer): String;
begin
  Result := '';
  try
    if (StartPos > 0) and (StartPos <= System.Length(Source)) and
      (Length > 0) then Result := Copy(Source, StartPos, Length);
  except
    on E: Exception do
    begin
      LogError(sb(['Error in SafeCopy: StartPos=', ns(StartPos),
        ', Length=', ns(Length), ', Source=', Copy(Source, 1, 50)]), E);
      Result := '';
    end;
  end;
end;

function SafeExpandFilename(const FileName: String): String;
begin
  Result := uBaseUtils.SafeExpandFilename(FileName);
end;

procedure SafeSetFocus(AControl: TControl);
begin
  // 1. Check if the control exists
  if AControl = nil then Exit;
  // 2. Must be a TWinControl (controls that can have a window handle)
  if not (AControl is TWinControl) then Exit;
  // 3. Control must have a real OS window handle before focus is meaningful
  if not TWinControl(AControl).HandleAllocated then Exit;
  // 4. Control must actually be on-screen, not just logically visible
  if not TWinControl(AControl).Showing then Exit;
  // 5. A control must be visible and enabled to receive focus
  if not TWinControl(AControl).CanFocus then Exit;
  TWinControl(AControl).SetFocus;
end;

procedure SetAllCursors(const CursorConstant: Integer);
begin
  // Screen.Cursor is the standard LCL/VCL mechanism: any control whose own
  // Cursor is left at crDefault transparently defers to it, so this single
  // assignment covers the whole app without walking every component's RTTI.
  // (It will NOT override a control that has an explicit, non-default
  // Cursor of its own - if that ever matters here, the old RTTI-walk
  // approach is what you'd need instead.)
  Screen.Cursor := TCursor(CursorConstant);
  Application.ProcessMessages; // Nudges the cursor to redraw immediately
end;

function ShowMessage(const AMessage: String; const bIsHidden: Boolean;
  const ADialogID: String = ''): Boolean; overload;
var
  bmp: TSmartBitmap;
  dlg: TSmartManagedDialog;
  MaxWidth, minWidth, dialogWidth: Integer;
begin
  Result := False;
  if bIsHidden then Exit;
  if ADialogID <> '' then
  begin
    dlg.Setup(ADialogID);
    if dlg.IsSilenced then Exit(True);
  end;
  MaxWidth := 800;
  minWidth := 250;
  bmp.Value.Canvas.Font.Assign(Screen.SystemFont);
  dialogWidth := bmp.Value.Canvas.TextWidth(AMessage) + 100;
  if dialogWidth < minWidth then dialogWidth := minWidth
  else if dialogWidth > MaxWidth then dialogWidth := MaxWidth;
  if ADialogID.IsEmpty then
  begin
    dlg.Setup('GlobalMessage');
    // No "Don't show again" without an ID of its own: every such message
    // shares this one, so ticking it on any of them silenced them all -
    // rename failures included.
    dlg.Value.VerificationText := '';
  end;
  dlg.Value.Caption := rsInformation;
  dlg.Value.Text := AMessage;
  dlg.Value.Width := dialogWidth;
  dlg.Value.CommonButtons := [tcbOK];
  dlg.Value.MainIcon := tdiInformation;
  Result := dlg.Execute;
end;

procedure SetReadOnly(AObject: TObject; AValue: Boolean);
var
  LField: TField;
begin
  if not Assigned(AObject) then Exit;
  if IsPublishedProp(AObject, 'ReadOnly') then
    SetPropValue(AObject, 'ReadOnly', AValue);
  if AObject is TDataSet then for LField in TDataSet(AObject).Fields do
      LField.ReadOnly := AValue;
end;

function StripNonAlphaNum(const s: String): String;
var
  i, ULen: Integer;
  CP: cardinal;
  Trimmed: String;
  sb: TStringBuilder;
begin
  // Walks codepoints, not bytes - same reasoning as FastRemovePunctuation
  // and NormalizeTitleAndYear, both of which were already converted. A byte
  // filter tests each byte of a multi-byte character against an ASCII-only
  // set and drops all of them, so a Cyrillic, Greek or CJK title reduced to
  // whatever ASCII it happened to contain. That matters more here than
  // elsewhere: this builds EPS.SORTORDER, which carries a UNIQUE index, so
  // two different non-Latin shows could collide on the same key.
  Result := '';
  Trimmed := Trim(s);
  if Trimmed = '' then Exit;
  sb := TStringBuilder.Create(Length(Trimmed));
  try
    i := 1;
    while i <= Length(Trimmed) do
    begin
      ULen := UTF8CodepointSize(@Trimmed[i]);
      if ULen = 1 then
      begin
        if Trimmed[i] in ['0'..'9', 'A'..'Z', 'a'..'z'] then
          sb.Append(Trimmed[i]);
      end
      else
      begin
        CP := UTF8CodepointToUnicode(@Trimmed[i], ULen);
        // TCharacter classifies the Basic Multilingual Plane (WideChar);
        // codepoints above it are dropped, same as punctuation always was.
        if (CP <= $FFFF) and TCharacter.IsLetterOrDigit(widechar(CP)) then
          sb.Append(Copy(Trimmed, i, ULen));
      end;
      Inc(i, ULen);
    end;
    Result := sb.ToString;
  finally
    sb.Free;
  end;
end;

procedure SwapString(var a, b: String);
begin
  specialize GenericSwap<String>(a, b);
end;

procedure ToggleBoolean(AObject: TObject;
  const APropName: String = 'ReadOnly');
begin
  uBaseUtils.ToggleBoolean(AObject, APropName);
end;

function ToolBarWidthSize(const AToolBar: TToolBar): Integer;
var
  i: Integer;
  w: Integer = 0;
  LControl: TControl;
  Guard: TDataLayoutGuard;
begin
  Result := 0;
  if not Assigned(AToolBar) or (AToolBar.ControlCount = 0) then Exit;
  Guard := TDataLayoutGuard.CreateLayout(AToolBar);
  for i := 0 to AToolBar.ControlCount - 1 do
  begin
    LControl := AToolBar.Controls[i];
    LControl.Left := w;
    w := w + LControl.Width;
  end;
  Result := w + 13;
end;

//jcf:format=on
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




function VarRecToVariant(const AVarRec: TVarRec): variant;
begin
  Result := uBaseUtils.VarRecToVariant(AVarRec);
end;

function sb(const s: String): String;
begin
  Result := uBaseUtils.sb(s);
end;

function sb(const Args: array of const): String;
begin
  Result := uBaseUtils.sb(Args);
end;

procedure sb(var Accum: String; const s: String);
begin
  uBaseUtils.sb(Accum, s);
end;

procedure sb(var Accum: String; const Args: array of const);
begin
  uBaseUtils.sb(Accum, Args);
end;

// Currently unused — kept as a reusable primitive for future contexts
// (e.g. non-interactive tools) where per-file logging to ALog isn't needed.
// See TForm1.actZipSourcesExecute / AddToZip for the interactive equivalent.
//procedure ZipFileList(AZipper: TZipper; const AZipFileName: String;
//  const AFiles: TStrings;
//  AOnProgress: Zipper.TProgressEvent = nil;
//  AOnStartFile: Zipper.TOnStartFileEvent = nil);
//var
//  i: Integer;
//  NewEntry: TFullZipFileEntry;
//begin
//  AZipper.FileName := AZipFileName;
//  AZipper.OnProgress := AOnProgress;
//  AZipper.OnStartFile := AOnStartFile;
//  for i := 0 to AFiles.Count - 1 do
//  begin
//    NewEntry := TFullZipFileEntry(AZipper.Entries.AddFileEntry(AFiles[i]));
//    NewEntry.ArchiveFileName := ExtractFileName(AFiles[i]);
//    NewEntry.CompressionLevel := clmax;
//  end;
//  AZipper.ZipAllFiles;
//end;

// =============================================================================
initialization
  DebugLog('uUtil.pas initialization');

end.
