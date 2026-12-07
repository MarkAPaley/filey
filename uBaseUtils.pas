{ Filey - uBaseUtils.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uBaseUtils

   The bottom layer: the few routines and settings both uManagedUtils and
   uUtils need - logging (DebugLog, LogError, debug.log/error.log), the
   app's folders (OpPath, CnfgFilePath, LaunchDir), and small string/file
   helpers. It uses neither of them, so the units stack one way:

     uBaseUtils      <- uManagedUtils (RAII records)
     uBaseUtils, uManagedUtils <- uUtils (everything else)

   uManagedUtils and uUtils used to use each other (implementation-only,
   which Pascal allows). With this unit underneath, initialization order is
   fixed by the dependencies: this unit first, then uManagedUtils, then
   uUtils - so the logs and OpPath exist before either of the others runs.

   Other units keep using uUtils: it has a routine of the same name for
   each of these that calls the one here, and aliases (absolute) for the
   variables, so nothing that calls uUtils.FileExists, uUtils.OpPath, ...
   needed to change, and which FileExists a unit gets is decided exactly as
   before. Only uManagedUtils and uUtils use this unit directly.

   EnsureOpenSSLDllsPresent can't live here (it uses uManagedUtils' RAII
   streams), so uManagedUtils reaches it through EnsureOpenSSLDllsHook,
   which uZipExtract's initialization sets.
============================================================================== }

unit uBaseUtils;

{$mode objfpc}{$H+}
{$MODESWITCH ImplicitFunctionSpecialization}
{$INLINE ON}
{$WARN 6058 off : Call to subroutine "$1" marked as inline is not inlined}

interface

uses
  Classes, LazLogger, SysUtils;

var
  // The canonical, single source of truth for the app's config/data
  // directory. Set in this unit's own initialization section (guaranteed
  // to run before any form-level code, including TForm1.Create),
  // deliberately so this unit never has to depend on TGlobals/g just to
  // know its own working directory. uMain's g.OpPath (a TFilePath, used
  // everywhere a TFilePath's own operators/methods are wanted) derives
  // from this value at startup rather than independently recomputing it -
  // see TForm1.Create. Other units read it as uUtils.OpPath (an alias).
  OpPath: UnicodeString;
  CnfgFilePath: UnicodeString; // resolved once, early, like OpPath
  // Portable mode: a filey.ini (PORTABLE_INI_NAME) beside the program -
  // beside the AppImage file, for an AppImage - makes filey keep everything
  // in that folder, for running from a USB stick: the ini itself is the
  // settings file, and OpPath is its filey-data subfolder instead of the
  // per-user config folder. Needs a folder filey can write to; otherwise
  // filey runs normally (and says why in debug.log). Decided once, in this
  // unit's initialization.
  IsPortable: Boolean;
  // The folder that holds filey.ini in portable mode, with a trailing
  // delimiter; '' otherwise.
  PortableFolder: UnicodeString;
  // The current directory filey was started in, before this unit's
  // initialization made OpPath the current directory instead. Launched
  // from a file manager that is the folder being shown (~/Downloads, for
  // an AppImage just downloaded); from a desktop launcher, usually $HOME.
  // Anything that wrote a relative path used to land there - see
  // IsStrayManifestFile and TForm1.CleanUpStrayFiles.
  LaunchDir: String;
  BannerString: String;
  // Separate instance from DebugLogger - always active in both Debug and
  // Release, unlike debug.log which is Debug-only.
  ErrorLogger: TLazLoggerFile;

  // uZipExtract.EnsureOpenSSLDllsPresent, set by its initialization. Called
  // by TSmartHTTP.Heal (uManagedUtils), which can't use uUtils. Use
  // EnsureOpenSSLDlls below rather than calling it directly.
  EnsureOpenSSLDllsHook: function: Boolean = nil;

const
  PORTABLE_INI_NAME = 'filey.ini';
  PORTABLE_DATA_DIR_NAME = 'filey-data';

function ASCIIFold(const s: String): String;
function CombinePath(const APath, AFileName: String): String;
procedure DebugLog(const Msg: String);
function DeleteIfExists(const AFileName: String): Boolean;
function efn(const fn: String): String;
function efnOnly(const fn: String): String;
// EnsureOpenSSLDllsHook's result, or False while it isn't set.
function EnsureOpenSSLDlls: Boolean;
function FileExists(const Path: String): Boolean;
procedure InitializeDebugLog(const FileName: String = 'debug.log');
procedure LogError(const AMessage: String; AException: Exception = nil);
// A line in error.log that isn't an error (marked INFO, not ERROR).
procedure LogInfo(const AMessage: String);
function SafeExpandFilename(const FileName: String): String;
function sb(const s: String): String; overload;
function sb(const Args: array of const): String; overload;
procedure sb(var Accum: String; const s: String); overload;
procedure sb(var Accum: String; const Args: array of const); overload;
procedure ToggleBoolean(AObject: TObject;
  const APropName: String = 'ReadOnly');
function UTF8ContainsText(const AText, ASubText: String): Boolean;
function UTF8ProperCase(const AText: String;
  const AWordDelims: TSysCharSet): String;
function VarRecToVariant(const AVarRec: TVarRec): variant;

implementation

uses
  db, DBGrids, Forms, Graphics, LazFileUtils, LazUTF8, TypInfo, Variants;

var
  // Serializes DebugLog and LogError (see DebugLog), so worker threads can
  // log. Set up first thing in this unit's initialization.
  //
  // System.TRTLCriticalSection, and System.EnterCriticalSection/
  // LeaveCriticalSection below, are qualified on purpose: on Windows the
  // Windows and JwaWindows units (interface uses) declare their own
  // TRTLCriticalSection (= _RTL_CRITICAL_SECTION) and Enter/Leave
  // functions, which would otherwise win, while InitCriticalSection and
  // DoneCriticalSection exist only in System and insist on its type.
  LogLock: System.TRTLCriticalSection;
  // What the portable-mode check found, for debug.log once it is open.
  PortableNote: String = '';

// The folder a portable filey.ini would be in: the AppImage file's folder
// when this is an AppImage (the program itself is inside the read-only
// mounted image), otherwise the program's own folder.
function ProgramHomeFolder: String;
var
  sAppImage, sAppDir, sExe: String;
begin
  sExe := ExpandFileName(ParamStr(0));
  Result := ExtractFilePath(sExe);
  {$IFDEF UNIX}
  sAppImage := GetEnvironmentVariable('APPIMAGE');
  sAppDir := GetEnvironmentVariable('APPDIR');
  if (sAppImage <> '') and (sAppDir <> '') then
  begin
    sAppDir := IncludeTrailingPathDelimiter(ExpandFileName(sAppDir));
    if Copy(sExe, 1, Length(sAppDir)) = sAppDir then
      Result := ExtractFilePath(ExpandFileName(sAppImage));
  end;
  {$ELSE}
  sAppImage := '';
  sAppDir := '';
  {$ENDIF}
end;

// True if a file can be made in ADir (it exists and is writable). Tried
// for real: read-only media, Program Files and permissions all show up the
// same way.
function CanWriteIn(const ADir: String): Boolean;
var
  sTest: String;
  H: THandle;
begin
  sTest := IncludeTrailingPathDelimiter(ADir) + '.filey-write-test';
  H := FileCreate(sTest);
  Result := H <> feInvalidHandle;
  if Result then
  begin
    FileClose(H);
    SysUtils.DeleteFile(sTest);
  end;
end;

// Sets IsPortable, PortableFolder and the data folder (returned, with a
// trailing delimiter). Falls back to the per-user config folder.
function ResolveDataFolder: String;
var
  sHome, sData: String;
begin
  Result := AppendPathDelim(GetAppConfigDir(False));
  IsPortable := False;
  PortableFolder := '';
  PortableNote := '';
  sHome := ProgramHomeFolder;
  if (sHome = '') or not FileExists(sHome + PORTABLE_INI_NAME) then Exit;
  sData := sHome + PORTABLE_DATA_DIR_NAME;
  // CreateDir, not ForceDirectories: sHome exists, so only the last level
  // can be missing, and ForceDirectories walks up through every parent
  // (which fails under Wine for some paths that are perfectly writable).
  if CanWriteIn(sHome) and (DirectoryExists(sData) or CreateDir(sData)) and
    CanWriteIn(sData) then
  begin
    IsPortable := True;
    PortableFolder := UTF8Decode(sHome);
    Result := AppendPathDelim(sData);
    PortableNote := sb(['Portable mode: ', PORTABLE_INI_NAME, ' found in "',
      sHome, '"; data in "', Result, '"']);
  end
  else
    PortableNote := sb([PORTABLE_INI_NAME, ' found in "', sHome,
      '", but that folder or its ', PORTABLE_DATA_DIR_NAME,
      ' subfolder cannot be written to: not portable, data in "', Result, '"']);
end;

function EnsureOpenSSLDlls: Boolean;
begin
  Result := Assigned(EnsureOpenSSLDllsHook) and EnsureOpenSSLDllsHook();
end;

function ASCIIFold(const s: String): String;
  // Converts accented/diacritic characters to their ASCII base equivalents.
  // Applied before building SEARCHTHIS so that searches for 'AKTA MANNISKOR'
  // correctly match 'ÄKTA MÄNNISKOR'.
var
  i: Integer = 0;
  CP: cardinal = 0;
  U: String = '';
  ULen: Integer = 0;
begin
  Result := '';
  if s.IsEmpty then Exit('');
  i := 1;
  while i <= Length(s) do
  begin
    ULen := UTF8CodepointSize(@s[i]);
    U := Copy(s, i, ULen);
    CP := UTF8CodepointToUnicode(@s[i], ULen);
    {(*}
      case CP of
        // A variants
        $00C0..$00C6, $0100, $0102, $0104 : Result := Result + 'A';
        $00E0..$00E6, $0101, $0103, $0105 : Result := Result + 'a';
        // C variants
        $00C7, $0106, $0108, $010C        : Result := Result + 'C';
        $00E7, $0107, $0109, $010D        : Result := Result + 'c';
        // D variants
        $00D0, $010E, $0110               : Result := Result + 'D';
        $00F0, $010F, $0111               : Result := Result + 'd';
        // E variants
        $00C8..$00CB, $0112, $0114, $0116,
        $0118, $011A                      : Result := Result + 'E';
        $00E8..$00EB, $0113, $0115, $0117,
        $0119, $011B                      : Result := Result + 'e';
        // G variants
        $011C, $011E, $0120, $0122        : Result := Result + 'G';
        $011D, $011F, $0121, $0123        : Result := Result + 'g';
        // H variants
        $0124, $0126                      : Result := Result + 'H';
        $0125, $0127                      : Result := Result + 'h';
        // I variants
        $00CC..$00CF, $0128, $012A, $012C,
        $012E, $0130                      : Result := Result + 'I';
        $00EC..$00EF, $0129, $012B, $012D,
        $012F, $0131                      : Result := Result + 'i';
        // J variants
        $0134                             : Result := Result + 'J';
        $0135                             : Result := Result + 'j';
        // K variants
        $0136                             : Result := Result + 'K';
        $0137                             : Result := Result + 'k';
        // L variants
        $0139, $013B, $013D, $013F, $0141 : Result := Result + 'L';
        $013A, $013C, $013E, $0140, $0142 : Result := Result + 'l';
        // N variants
        $00D1, $0143, $0145, $0147, $014A : Result := Result + 'N';
        $00F1, $0144, $0146, $0148, $014B : Result := Result + 'n';
        // O variants
        $00D2..$00D6, $00D8, $014C, $014E,
        $0150                             : Result := Result + 'O';
        $00F2..$00F6, $00F8, $014D, $014F,
        $0151                             : Result := Result + 'o';
        // R variants
        $0154, $0156, $0158               : Result := Result + 'R';
        $0155, $0157, $0159               : Result := Result + 'r';
        // S variants
        $015A, $015C, $015E, $0160        : Result := Result + 'S';
        $015B, $015D, $015F, $0161        : Result := Result + 's';
        // T variants
        $0162, $0164, $0166               : Result := Result + 'T';
        $0163, $0165, $0167               : Result := Result + 't';
        // U variants
        $00D9..$00DC, $0168, $016A, $016C,
        $016E, $0170, $0172               : Result := Result + 'U';
        $00F9..$00FC, $0169, $016B, $016D,
        $016F, $0171, $0173               : Result := Result + 'u';
        // W variants
        $0174                             : Result := Result + 'W';
        $0175                             : Result := Result + 'w';
        // Y variants
        $00DD, $0176, $0178               : Result := Result + 'Y';
        $00FD, $00FF, $0177               : Result := Result + 'y';
        // Z variants
        $0179, $017B, $017D               : Result := Result + 'Z';
        $017A, $017C, $017E               : Result := Result + 'z';
        // AE, OE, ss ligatures
        $0152                             : Result := Result + 'OE';
        $0153                             : Result := Result + 'oe';
        $00DF                             : Result := Result + 'ss';
        else
          Result := Result + U;  // Pass through unchanged (ASCII, Arabic, CJK, etc.)
      end;
      {(*}
      Inc(I, ULen);
    end;
end;

// Cross-platform, delimiter-correct path join (directory + filename): the
// same as TFilePath.Combine (uManagedUtils), for call sites that just want
// the resulting String.
function CombinePath(const APath, AFileName: String): String;
begin
  Result := AppendPathDelim(APath) + AFileName;
end;

function UTF8ContainsText(const AText, ASubText: String): Boolean;
begin
  Result := UTF8Pos(UTF8LowerCase(ASubText), UTF8LowerCase(AText)) > 0;
end;

function UTF8ProperCase(const AText: String;
  const AWordDelims: TSysCharSet): String;
var
  i, CharLen: Integer;
  AtWordStart: Boolean;
  CurChar: String;
begin
  Result := '';
  AtWordStart := True;
  i := 1;
  while i <= Length(AText) do
  begin
    CharLen := UTF8CodepointSize(PChar(@AText[i]));
    CurChar := Copy(AText, i, CharLen);
    if AtWordStart then Result := Result + UTF8UpperCase(CurChar)
    else
      Result := Result + CurChar;
    AtWordStart := (CharLen = 1) and (AText[i] in AWordDelims);
    Inc(i, CharLen);
  end;
end;

// Thin wrapper around LazLogger's DebugLn: adds a timestamp prefix (DebugLn
// doesn't supply one on its own) and otherwise defers to LazLogger's own
// file handling and buffering. LogLock makes it safe to call from worker
// threads (RunParallel jobs, RunEx threads): it keeps two threads from
// writing at once, and keeps each line in one piece on the console and in
// debug.log alike, without relying on how thread-safe a given LazLogger
// version happens to be.
procedure DebugLog(const Msg: String);
{$IFDEF DEBUG}
var
  FormattedMsg: String;
begin
  FormattedMsg := Format('[%s] %s',
    [FormatDateTime('YYYY-MM-DD hh:nn:ss', Now), Msg]);
  System.EnterCriticalSection(LogLock);
  try
    WriteLn(StdErr, FormattedMsg); // console echo, same as before
    // StdErr is per thread in FPC, each with its own buffer: flushed here,
    // inside the lock, so lines from different threads can't splice.
    Flush(StdErr);
    DebugLn(FormattedMsg);        // file logging, now owned by LazLogger
  finally
    System.LeaveCriticalSection(LogLock);
  end;
end;
{$ELSE}
begin
  // Compiles to nothing in Release mode
end;
{$ENDIF}

function DeleteIfExists(const AFileName: String): Boolean;
begin
  Result := False;
  if FileExists(AFileName) then Result := DeleteFile(AFileName);
end;

function efn(const fn: String): String;
begin
  Result := ExtractFileName(fn);
end;

function efnOnly(const fn: String): String;
begin
  Result := ExtractFileNameOnly(fn);
end;

function FileExists(const Path: String): Boolean;
var
  Info: TUnicodeSearchRec;
begin
  Result := False;
  Info := Default(TUnicodeSearchRec);
  FillChar(Info, SizeOf(Info), 0);
  if (SysUtils.FindFirst(UnicodeString(Path), faAnyFile, Info) = 0) and
    ((Info.Attr and faDirectory) <> faDirectory) then Result := True;
  SysUtils.FindClose(Info);
end;

type
  // TLazLoggerFile.FileHandle is protected; a descendant declared here may
  // set it.
  TLazLoggerFileAccess = class(TLazLoggerFile);

procedure InitializeDebugLog(const FileName: String = 'debug.log');
begin
  {$IFDEF DEBUG}
    DeleteIfExists(CombinePath(OpPath, FileName));
    // First, since CloseLogFileBetweenWrites below is a setting of the
    // file handle: one that writes straight to the file from any thread,
    // under its own lock. LazLogger's default handle instead queues a
    // worker thread's lines for the main thread to write (TThread.Queue)
    // and drops whatever is still queued when the program ends - so lines
    // logged by RunParallel jobs and RunEx threads could go missing.
    TLazLoggerFileAccess(DebugLogger).FileHandle :=
      TLazLoggerFileHandleThreadSave.Create;
    // Hand this off to LazLogger's own logger instance rather than managing
    // a file handle ourselves - DebugLogger (from the LazLogger unit, already
    // in this unit's uses clause) owns the file, reopening/closing it as
    // needed and serializing access across threads.
    DebugLogger.LogName := CombinePath(OpPath, FileName);
    // Without this, LazLogger keeps the file handle open across writes and
    // only truly commits them to disk when the file eventually gets
    // closed (app shutdown, or LazLogger's own internal reasons to reopen
    // it). Reading debug.log while the app is still running - or after a
    // hard crash that never got to close it - previously could show the
    // file trailing off mid-line, with everything after the last flush
    // simply not there yet. Forcing a close (and reopen) after every
    // single write costs an extra file-open syscall per DebugLog call,
    // which is immaterial at this log's actual volume, in exchange for
    // every line being durably on disk the instant it's written.
    DebugLogger.CloseLogFileBetweenWrites := True;
  {$ELSE}
  // Release still has to give LazLogger somewhere to write. With LogName
  // empty it falls back to the std handles, and a -WG build has none, so it
  // allocates the console that ends up sitting behind the form.
  DebugLogger.LogName := {$IFDEF WINDOWS}'NUL'{$ELSE}'/dev/null'{$ENDIF};
  {$ENDIF}
end;

procedure InitializeErrorLog(const FileName: String = 'error.log');
const
  // Past this, error.log becomes error.log.old (replacing the one before),
  // and a new error.log is started.
  MAX_ERROR_LOG_BYTES = 1024 * 1024;
var
  sLog: String;
begin
  // Deliberately not deleted on startup, unlike debug.log - errors should
  // accumulate across runs so a rare failure isn't lost the next time the
  // app happens to launch cleanly. Kept to a size, though: it used to grow
  // for as long as Filey was installed.
  sLog := CombinePath(OpPath, FileName);
  if FileSizeUtf8(sLog) > MAX_ERROR_LOG_BYTES then
  begin
    DeleteIfExists(sLog + '.old');
    RenameFile(sLog, sLog + '.old');
  end;
  ErrorLogger := TLazLoggerFile.Create;
  // Written straight from any thread - see InitializeDebugLog.
  TLazLoggerFileAccess(ErrorLogger).FileHandle :=
    TLazLoggerFileHandleThreadSave.Create;
  ErrorLogger.LogName := CombinePath(OpPath, FileName);
  // Same reasoning as DebugLogger above, and it matters even more here:
  // error.log is the one place a crash's last words are expected to
  // survive the crash itself, in both Debug and Release builds.
  ErrorLogger.CloseLogFileBetweenWrites := True;
end;

// Writes ALine to error.log (timestamped) and debug.log. The run's
// startup banner goes first, before the run's first line: error.log holds
// many runs, so each run's lines need their marker - but a run with
// nothing to report now adds nothing, where every start (even --help)
// used to add a banner logged as an ERROR.
procedure WriteErrorLog(const ALine: String);
begin
  // LogLock: see DebugLog. Critical sections are recursive, so DebugLog
  // taking it again inside is fine.
  System.EnterCriticalSection(LogLock);
  try
    if not Assigned(ErrorLogger) then Exit;
    if BannerString <> '' then
    begin
      ErrorLogger.DebugLn(Format('[%s] INFO: %s',
        [FormatDateTime('YYYY-MM-DD hh:nn:ss', Now), BannerString]));
      BannerString := '';
    end;
    ErrorLogger.DebugLn(Format('[%s]',
      [FormatDateTime('YYYY-MM-DD hh:nn:ss', Now)]) + ALine);
    DebugLog(ALine); // debug.log too (Debug builds only); timestamps itself
  finally
    System.LeaveCriticalSection(LogLock);
  end;
end;

procedure LogInfo(const AMessage: String);
begin
  WriteErrorLog(' INFO: ' + AMessage);
end;

procedure LogError(const AMessage: String; AException: Exception = nil);
var
  LogMessage: String;
begin
  LogMessage := ' ERROR: ' + AMessage;
  if Assigned(AException) then
    LogMessage := LogMessage + ' Exception: ' + AException.Message;
  // error.log gets its own timestamp (WriteErrorLog) since, unlike
  // debug.log, ErrorLogger.DebugLn doesn't add one on its own - and
  // error.log is written in both Debug and Release builds, so it can't
  // rely on DebugLog's DEBUG-only formatting to supply it.
  WriteErrorLog(LogMessage);
end;

procedure ToggleBoolean(AObject: TObject;
  const APropName: String = 'ReadOnly');
var
  TargetState: Boolean = False;
  IsDatasetLocked: Boolean = False;
begin
  if not Assigned(AObject) then Exit;

  if AObject is TDataSet then
    IsDatasetLocked := not TDataSet(AObject).CanModify
  else if AObject is TCustomDBGrid then
    if Assigned(TCustomDBGrid(AObject).DataSource) and
      Assigned(TCustomDBGrid(AObject).DataSource.DataSet) then
      IsDatasetLocked := not TCustomDBGrid(AObject).DataSource.DataSet.CanModify;

  // If the environment is locked, ReadOnly MUST be True; otherwise flip
  if IsDatasetLocked then TargetState := True
  else TargetState := not GetPropValue(AObject, APropName);

  if IsPublishedProp(AObject, APropName) then
  begin
    SetPropValue(AObject, APropName, TargetState);
    if (AObject is TCustomDBGrid) and SameText(APropName, 'ReadOnly') then
    begin
      if TargetState then TCustomDBGrid(AObject).Color := clBtnFace
      else TCustomDBGrid(AObject).Color := clWindow;
    end;
  end;
end;

function VarRecToVariant(const AVarRec: TVarRec): variant;
begin
  case AVarRec.VType of
    vtAnsiString: Result := ansistring(AVarRec.VAnsiString);
    vtBoolean: Result := AVarRec.VBoolean;
    vtChar: Result := AVarRec.VChar;
    vtCurrency: Result := AVarRec.VCurrency^;
    vtExtended: Result := AVarRec.VExtended^;
    vtInt64: Result := AVarRec.VInt64^;
    vtInteger: Result := AVarRec.VInteger;
    vtInterface: Result := IUnknown(AVarRec.VInterface);
    vtPChar: Result := AVarRec.VPChar;
    vtPWideChar: Result := AVarRec.VPWideChar;
    vtString: Result := AVarRec.VString^;
    vtUnicodeString: Result := UnicodeString(AVarRec.VUnicodeString);
    vtVariant: Result := AVarRec.VVariant^;
    vtWideChar: Result := AVarRec.VWideChar;
    vtWideString: Result := WideString(AVarRec.VWideString);
    else
      Result := Null;
  end;
end;

// Renders one array-of-const element as a String. Shared by both sb()
// overloads below. Pure function - no shared state, nothing to leak or
// alias, so unlike the old AppendVarRecToBuilder there is no thread or
// reentrancy story to worry about here at all.
function VarRecToStr(const Arg: TVarRec): String;
begin
  case Arg.VType of
    vtAnsiString: Result := string(Arg.VAnsiString);
    vtBoolean: Result := BoolToStr(Arg.VBoolean, True);
    vtChar: Result := Arg.VChar;
    vtInt64: Result := IntToStr(Arg.VInt64^);
    vtInteger: Result := IntToStr(Arg.VInteger);
    vtUnicodeString: Result := UnicodeString(Arg.VUnicodeString);
    else
      Result := VarToStr(VarRecToVariant(Arg));
  end;
end;

function sb(const s: String): String;
begin
  Result := s;
end;

// Callers pass a handful of pieces (single digits, occasionally low tens)
// per call - never an accumulation loop - so plain concatenation costs
// nothing measurable here and needs no builder, shared or local.
function sb(const Args: array of const): String;
var
  i: Integer;
begin
  Result := '';
  for i := Low(Args) to High(Args) do Result := Result + VarRecToStr(Args[i]);
end;

// Local-accumulator overloads - append straight into the caller's own var,
// no shared/global state, so no clear/reset step and no reentrancy story.
// String here is AnsiString ({$mode objfpc}{$H+}; UTF-8 under Lazarus), so
// it is reference-counted: nothing to Free, unlike a TStringBuilder, and
// when Accum is the only reference the append resizes it in place rather
// than copying. For a genuinely large accumulation loop, use a local
// TStringBuilder instead, as StripNonAlphaNum does.
procedure sb(var Accum: String; const s: String);
begin
  Accum := Accum + s;
end;

procedure sb(var Accum: String; const Args: array of const);
var
  i: Integer;
begin
  for i := Low(Args) to High(Args) do Accum := Accum + VarRecToStr(Args[i]);
end;

function SafeExpandFilename(const FileName: String): String;
begin
  Result := '';
  if Length(FileName) = 0 then Exit;
  try
    Result := CleanAndExpandFilename(FileName);
  except
    on E: Exception do
    begin
      LogError(sb(['Error expanding filename: ',
        Copy(FileName, 1, 50)]), E);
      Result := FileName; // Return original on error
    end;
  end;
end;

// =============================================================================
initialization
  InitCriticalSection(LogLock);
  OpPath := UTF8Decode(ResolveDataFolder);
  // Both loggers below open files inside OpPath. On a first run that
  // directory does not exist yet, and TForm1.Create's ForceDirectories call
  // is far too late - this unit's initialization is guaranteed to run
  // first, which is the whole reason OpPath lives here.
  ForceDirectories(OpPath);
  // The folder filey was started in is the user's - ~/Downloads, $HOME,
  // wherever a file manager happened to be - not a place for filey to
  // write. OpPath is made the current directory instead, so anything that
  // writes a relative path (filey's own bugs, a library's scratch files)
  // ends up among filey's own files. Every path filey works with is
  // absolute: dropped files, dialog results, tools found on PATH, and
  // ParamStr(0). RenameListItem changes the directory for a moment and
  // puts back whatever it found.
  LaunchDir := GetCurrentDir;
  SetCurrentDir(UTF8Encode(OpPath));
  // The same folder: in portable mode too (filey.ini itself, the settings
  // file, is then in PortableFolder - see TForm1.Create).
  CnfgFilePath := OpPath;
  ForceDirectories(CnfgFilePath);

  InitializeDebugLog;
  InitializeErrorLog;
  // Startup banner, logged to BOTH debug.log and error.log, before any
  // other line either file receives. Exists because logs from Linux,
  // native Windows, and Wine (which itself further splits into Debug vs
  // Release builds, and can use either the legacy "Local Settings\
  // Application Data" path or the modern "AppData\Local" one depending on
  // the Wine version/config) are otherwise visually near-identical -
  // several rounds of cross-environment debugging were lost to
  // misidentifying which log came from which combination. Only the
  // compile-time-cheap facts are logged here (OS target and Debug/Release
  // are both {$IFDEF}s, resolved at compile time - no runtime OS/version
  // detection has run yet at this point in unit initialization order).
  // Uses ExtractFileName(Application.ExeName), NOT Application.Title -
  // uMain.pas's own initialization section is what sets Application.Title
  // to 'filey', and per uses-clause dependency order that unit's
  // initialization runs AFTER this one's, so Application.Title is not yet
  // set to anything meaningful here. Application.ExeName is populated by
  // the LCL itself before any unit initialization runs, so it is safe
  // this early, and identifies the exact binary (including version, if
  // that is embedded in the filename) regardless of Title timing.
  // TForm1.Create logs a second, fuller banner once GetPreciseOSInfo and
  // the app's own FileVersion are actually available (see uMain.pas) -
  // this early one exists purely so SOME identifying line is present even
  // if the app crashes before TForm1.Create's banner gets a chance to run,
  // which is exactly the scenario that motivated adding this at all.
  BannerString := sb(['=== STARTUP: ',
    ExtractFileName(Application.ExeName), ' ',
    {$IFDEF DEBUG}'[DEBUG build]'{$ELSE}'[RELEASE build]'{$ENDIF}, ' ',
    {$IFDEF WPO}'[WPO build] ',{$ENDIF}
    {$IFDEF WINDOWS}'[Windows target - Wine if run under Wine]'
    {$ELSE}{$IFDEF LINUX}'[Linux target]'{$ELSE}'[unknown target]'
  {$ENDIF}{$ENDIF}, ' PID=', System.GetProcessID.ToString, ' exe="', Application.ExeName, '" ===']);
  DebugLog(BannerString);
  // Not written to error.log yet: WriteErrorLog puts it before this run's
  // first error.log line, if there is one.
  DebugLog(sb(['Started in "', LaunchDir, '"; working directory now "',
    GetCurrentDir, '"']));
  if PortableNote <> '' then DebugLog(PortableNote);

finalization
  // InitializeErrorLog constructs this; nothing was releasing it.
  FreeAndNil(ErrorLogger);
  DoneCriticalSection(LogLock);

end.
