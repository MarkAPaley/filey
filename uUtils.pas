{ Filey - uUtils.pas

Copyright (C) 2026–2027 Mark A Paley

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
   (TSmartStrings, TSmartFileStream, TSmartHTTP, ...), so
   this unit uses uManagedUtils (implementation only - none of its types
   appear in this unit's public signatures). uManagedUtils does NOT use this
   unit: the few things it needs (logging, OpPath, FileExists, CombinePath,
   ...) live in uBaseUtils.pas, underneath both. This unit keeps a routine
   of the same name for each of those, which calls the uBaseUtils one, and
   aliases for its variables, so existing callers are unchanged. See
   uBaseUtils' banner comment.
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
  // JwaWindows declares InterlockedIncrement, InterlockedDecrement,
  // InterlockedExchange(Add) and InterlockedCompareExchange as imports
  // from kernel32.dll, which 64-bit Windows does not export (they are
  // compiler intrinsics there). In any unit that uses JwaWindows, a bare
  // InterlockedIncrement(...) resolves to that import, and filey.exe then
  // fails to start on Win64 with "The procedure entry point
  // InterlockedIncrement could not be located" (3.5.1 and 3.5.3 did).
  // Always call these as System.InterLockedIncrement etc.; bundleme.sh
  // refuses to package a win64 filey.exe that imports any of them.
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

  TBooleanArray = array of Boolean;
  TIntegerArray = array of Integer;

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
  OpPath: String absolute uBaseUtils.OpPath;
  CnfgFilePath: String absolute uBaseUtils.CnfgFilePath;
  LaunchDir: String absolute uBaseUtils.LaunchDir;
  IsPortable: Boolean absolute uBaseUtils.IsPortable;
  PortableFolder: unicodestring absolute uBaseUtils.PortableFolder;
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
// Which video a sidecar (subtitles, .nfo) belongs to: its index in AVideos, or
// -1. Every name is a full path without its extension, in lower case. The
// video has the same name, or the same up to a dot ("ep1.en" goes with
// "ep1") or a language ("ep1-en", see SidecarTag), and is in the same folder or one above it (Subs/ep1.srt). The
// longest name wins, then the nearest folder.
function FindVideoFor(AVideos: TStrings; const AFile: String): Integer;
// Adds APath to AList, or, when APath is a folder, every file in it and
// its subfolders whose extension is in AExtensions ('.MKV', in any letter
// case), sorted by path. A file that is itself APath is always added. Hidden and system files and subfolders
// (.DS_Store, Thumbs.db, .Trash-1000) are left out, and so are subfolders
// that are links: one that points back up would never end. The folder
// itself is always read, hidden or a link or not.
procedure ExpandDroppedPath(const APath: String;
  AList, AExtensions: TStrings);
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
function HasInternetConnection: Boolean;
function GetWineVersion: unicodestring;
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
// AAllCaption, if given, replaces the caption of the mbAll button.
function MessageDlgEx(const AMsg: String; ADlgType: TMsgDlgType;
  AButtons: TMsgDlgButtons; AParent: TForm = nil;
  const AAllCaption: String = ''): TModalResult;
// Gives the button of ADialog (from CreateMessageDialog) that answers
// AResult the caption ACaption, and makes room for it: the dialog was laid
// out for the standard caption.
procedure SetDialogButtonCaption(ADialog: TForm; AResult: TModalResult;
  const ACaption: String);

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
// What a sidecar's name adds to its video's to say which language it is in,
// as Plex and Jellyfin read it: ".nl" for "ep1-nl" and "ep1", ".pt-BR" for
// "ep1.pt-BR", ".en.forced" for "ep1.en.forced". '' when it adds nothing, or
// anything else. Both names are without folder and extension.
function SidecarTag(const AFile, AVideo: String): String;
// Takes the user's own notes, marked with {curly braces}, out of a file name
// (without its folder), so they aren't read as part of the title or episode
// name. ANotes: the notes as written, braces included, a space between them;
// '' if there are none. A brace without its partner is no note, and neither
// is one that is the whole name.
//   'Show S59E12 {Tony gets shot}.mkv'
//     -> 'Show S59E12.mkv', '{Tony gets shot}'
procedure SplitNotes(const AName: String; out AWithout, ANotes: String);
procedure SwapString(var a, b: String);
procedure ToggleBoolean(AObject: TObject;
  const APropName: String = 'ReadOnly');
function ToolBarWidthSize(const AToolBar: TToolBar): Integer;
function UTF8ContainsText(const AText, ASubText: String): Boolean;
function UTF8ProperCase(const AText: String;
  const AWordDelims: TSysCharSet): String;
function VarRecToVariant(const AVarRec: TVarRec): variant;

//jcf:format=on

// =============================================================================
implementation

// =============================================================================

uses
  Buttons, Character, db, FileUtil, Graphics, LazFileUtils, LazUTF8,
  LConvEncoding, Math, StrUtils, SynEdit, TypInfo,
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
      if FileExists(CounterFileName) then
        if not DeleteFile(CounterFileName) then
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
      AText := Format(rsCannotBackupFile, [FileName, CounterFileName]);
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
    (E is EAssertionFailed) or (E is EInvalidCast) or
    (E is ERangeError) or (E is EIntOverflow) or (E is EDivByZero) or
    (E is EZeroDivide);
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
  for iStd in cHeights do if (iHeight >= iStd) and
      (iHeight <= iStd + iStd div 50) then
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

function SidecarTag(const AFile, AVideo: String): String;
const
  LANGUAGES =
    // ISO 639-1
    ' aa ab ae af ak am an ar as av ay az ba be bg bh bi bm bn bo br bs ca ce'
    +
    ' ch co cr cs cu cv cy da de dv dz ee el en eo es et eu fa ff fi fj fo fr'
    +
    ' fy ga gd gl gn gu gv ha he hi ho hr ht hu hy hz ia id ie ig ii ik io is'
    +
    ' it iu iw ja jv ka kg ki kj kk kl km kn ko kr ks ku kv kw ky la lb lg li'
    +
    ' ln lo lt lu lv mg mh mi mk ml mn mr ms mt my na nb nd ne ng nl nn no nr'
    +
    ' nv ny oc oj om or os pa pi pl ps pt qu rm rn ro ru rw sa sc sd se sg si'
    +
    ' sk sl sm sn so sq sr ss st su sv sw ta te tg th ti tk tl tn to tr ts tt'
    +
    ' tw ty ug uk ur uz ve vi vo wa wo xh yi yo za zh zu' +
    // The usual three-letter ones
    ' alb ara arm baq ben bos bul cat ces chi cze dan deu dut ell eng est eus'
    +
    ' fas fil fin fra fre geo ger glg gre heb hin hrv hun hye ice ind isl ita'
    +
    ' jpn kat kor lav lit mac may mkd msa nld nob nor per pob pol por ron rum'
    +
    ' rus slk slo slv spa sqi srp swe tam tel tha tur ukr urd vie zho' +
    // Written out
    ' arabic chinese czech danish dutch english finnish french german greek' +
    ' hebrew hungarian italian japanese korean norwegian polish portuguese' +
    ' romanian russian spanish swedish turkish ukrainian ';
  // After a language, and joined to it with a hyphen.
  REGIONS = ' 419 ar at au be br ca ch cn cyrl de es fr gb hans hant hk ie in'
    + ' latn mo mx nl nz pt sg tw uk us za ';
  FLAGS = ' cc default forced foreign full hi sdh ';
var
  bLanguage: Boolean = False;
  s, sKey: String;

  function IsIn(const AList: String): Boolean;
  begin
    Result := (sKey <> '  ') and (Pos(sKey, AList) > 0);
  end;

begin
  Result := '';
  if not UTF8LowerCase(AFile).StartsWith(UTF8LowerCase(AVideo)) then Exit;
  s := Copy(AFile, Length(AVideo) + 1, Length(AFile));
  if (s = '') or not (s[1] in ['.', '-', '_']) then Exit;
  for s in Copy(s, 2, Length(s)).Split(['.', '-', '_']) do
  begin
    sKey := ' ' + LowerCase(s) + ' ';
    if bLanguage and IsIn(REGIONS) then
    begin
      Result := Result + '-' + s;
      bLanguage := False;
    end
    else if IsIn(LANGUAGES) or IsIn(FLAGS) then
    begin
      Result := Result + '.' + s;
      bLanguage := not IsIn(FLAGS);
    end
    else
      Exit('');
  end;
end;

// Byte by byte: everything tested for is ASCII, never part of a multi-byte
// UTF-8 character.
procedure SplitNotes(const AName: String; out AWithout, ANotes: String);
const
  SEPARATORS: TSysCharSet = [' ', '.', '_', '-'];

  // The '}' that closes the '{' at AStart, any pairs inside it skipped; 0
  // if there is none.
  function ClosingBrace(AStart: Integer): Integer;
  var
    iDepth: Integer = 0;
  begin
    for Result := AStart to Length(AWithout) do
      case AWithout[Result] of
        '{': Inc(iDepth);
        '}':
        begin
          Dec(iDepth);
          if iDepth = 0 then Exit;
        end;
      end;
    Result := 0;
  end;

var
  i, iClose: Integer;
  sAfter, sBefore, sNote: String;
begin
  AWithout := AName;
  ANotes := '';
  i := 1;
  while i <= Length(AWithout) do
  begin
    iClose := 0;
    if AWithout[i] = '{' then iClose := ClosingBrace(i);
    if iClose = 0 then
    begin
      Inc(i);
      Continue;
    end;
    sNote := Copy(AWithout, i, iClose - i + 1);
    if Trim(Copy(sNote, 2, Length(sNote) - 2)) <> '' then
      ANotes := Trim(ANotes + ' ' + sNote);
    // One separator, not two, where the note was; and one if it had none.
    sBefore := Copy(AWithout, 1, i - 1);
    sAfter := Copy(AWithout, iClose + 1, MaxInt);
    if (sAfter = '') or (sAfter[1] in SEPARATORS) then
      sBefore := TrimRightSet(sBefore, SEPARATORS)
    else if (sBefore <> '') and not
      (sBefore[Length(sBefore)] in SEPARATORS) then
      sBefore := sBefore + ' ';
    if sBefore = '' then sAfter := TrimLeft(sAfter);
    AWithout := sBefore + sAfter;
    i := Length(sBefore) + 1;
  end;
  // Nothing but notes: they are the file's name.
  if (AWithout = '') or (AWithout[1] = '.') then
  begin
    AWithout := AName;
    ANotes := '';
  end;
end;

function FindVideoFor(AVideos: TStrings; const AFile: String): Integer;
var
  i, BestDir, BestName: Integer;
  sDir, sFileDir, sFileName, sName: String;
begin
  Result := -1;
  BestDir := 0;
  BestName := 0;
  sFileDir := ExtractFilePath(AFile);
  sFileName := ExtractFileName(AFile);
  for i := 0 to AVideos.Count - 1 do
  begin
    sName := ExtractFileName(AVideos[i]);
    if (sName = '') or ((sFileName <> sName) and not
      sFileName.StartsWith(sName + '.') and
      (SidecarTag(sFileName, sName) = '')) then Continue;
    sDir := ExtractFilePath(AVideos[i]);
    if not sFileDir.StartsWith(sDir) then Continue;
    if (Length(sName) > BestName) or
      ((Length(sName) = BestName) and (Length(sDir) > BestDir)) then
    begin
      Result := i;
      BestName := Length(sName);
      BestDir := Length(sDir);
    end;
  end;
end;

procedure ExpandDroppedPath(const APath: String;
  AList, AExtensions: TStrings);
var
  Found: TSmartStrings;

  procedure ScanDir(const ADir: String);
  var
    SR: TSearchRec;
  begin
    // faSymLink isn't part of faAnyFile. On Linux, links are only reported
    // as links when it is asked for.
    if SysUtils.FindFirst(CombinePath(ADir, '*'), faAnyFile or
      faSymLink, SR) = 0 then try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') or
          ((SR.Attr and (faHidden or faSysFile)) <> 0) then Continue;
        if (SR.Attr and faDirectory) = 0 then
        begin
          if AExtensions.IndexOf(ExtractFileExt(SR.Name)) >= 0 then
            Found.Value.Add(CombinePath(ADir, SR.Name));
        end
        else if (SR.Attr and faSymLink) = 0 then
          ScanDir(CombinePath(ADir, SR.Name));
      until SysUtils.FindNext(SR) <> 0;
    finally
      SysUtils.FindClose(SR);
    end;
  end;

begin
  if not DirectoryExists(APath) then
  begin
    AList.Add(APath);
    Exit;
  end;
  ScanDir(APath);
  Found.Value.Sort;
  AList.AddStrings(Found.Value);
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

function GetWineVersion: unicodestring;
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
  Result := unicodestring(IfThen(BuildStr <> '', BuildStr, VersionStr));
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
  AButtons: TMsgDlgButtons; AParent: TForm = nil;
  const AAllCaption: String = ''): TModalResult;
var
  MsgFrm: TSmartForm;
  WA: TRect;
begin
  if AParent = nil then AParent := Application.MainForm;
  MsgFrm.SetValue(CreateMessageDialog(AMsg, ADlgType, AButtons));
  {$IFDEF WINDOWS}
  // The LCL sizes the message in the form's font but draws it in Windows'
  // own message font, which can be wider: a long message then wrapped once
  // more than there was room for, and lost its last line. Once the form's
  // font has been set, to anything, it draws with that one too.
  MsgFrm.Value.Font.Color := clWindowText;
  {$ENDIF}
  // Before the centring below: it can widen the form.
  if AAllCaption <> '' then
    SetDialogButtonCaption(MsgFrm.Value, mrAll, AAllCaption);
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

procedure SetDialogButtonCaption(ADialog: TForm; AResult: TModalResult;
  const ACaption: String);
var
  Btn: TBitBtn;
  i, iGap, iLeft, iMargin, iTotal, iPrefW, iPrefH: Integer;
begin
  iTotal := 0;
  iGap := ADialog.Scale96ToFont(10); // as the LCL spaces them
  iMargin := iGap;
  for i := 0 to ADialog.ComponentCount - 1 do
    if ADialog.Components[i] is TBitBtn then
    begin
      Btn := TBitBtn(ADialog.Components[i]);
      if Btn.ModalResult = AResult then
      begin
        Btn.Caption := ACaption;
        Btn.HandleNeeded;
        iPrefW := 0;
        iPrefH := 0;
        Btn.GetPreferredSize(iPrefW, iPrefH, True);
        if iPrefW > Btn.Width then Btn.Width := iPrefW;
      end;
      Inc(iTotal, Btn.Width + iGap);
    end;
  if iTotal = 0 then Exit;
  Dec(iTotal, iGap);
  if ADialog.ClientWidth < iTotal + 2 * iMargin then
    ADialog.ClientWidth := iTotal + 2 * iMargin;
  // Centred again, in the order they were created in.
  iLeft := (ADialog.ClientWidth - iTotal) div 2;
  for i := 0 to ADialog.ComponentCount - 1 do
    if ADialog.Components[i] is TBitBtn then
    begin
      Btn := TBitBtn(ADialog.Components[i]);
      Btn.Left := iLeft;
      Inc(iLeft, Btn.Width + iGap);
    end;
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
  sb: TSmartStringBuilder;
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
  sb.SetValue(TStringBuilder.Create(Length(Trimmed)));
  i := 1;
  while i <= Length(Trimmed) do
  begin
    ULen := UTF8CodepointSize(@Trimmed[i]);
    if ULen = 1 then
    begin
      if Trimmed[i] in ['0'..'9', 'A'..'Z', 'a'..'z'] then
        sb.Value.Append(Trimmed[i]);
    end
    else
    begin
      CP := UTF8CodepointToUnicode(@Trimmed[i], ULen);
      // TCharacter classifies the Basic Multilingual Plane (WideChar);
      // codepoints above it are dropped, same as punctuation always was.
      if (CP <= $FFFF) and TCharacter.IsLetterOrDigit(widechar(CP)) then
        sb.Value.Append(Copy(Trimmed, i, ULen));
    end;
    Inc(i, ULen);
  end;
  Result := sb.Value.ToString;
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
