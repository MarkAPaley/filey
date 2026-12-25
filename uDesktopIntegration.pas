{ Filey - uDesktopIntegration.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uDesktopIntegration

   Makes filey startable from the desktop:
     - Linux: a desktop launcher and an application-menu entry
       (filey.desktop), repaired when the program they name is gone;
     - Windows: a desktop shortcut (Filey.lnk) -- except in a Microsoft
       Store (MSIX) install, where a shortcut to filey.exe in the protected
       WindowsApps folder could not start it; Windows gives a Store app its
       own Start menu entry instead (RunningAsStoreApp);
     - Wine: Linux launchers that start filey.exe through Wine
       (Filey-Wine.desktop).

   Extracted from TForm1 (CreateDesktopShortcut, CreateLinuxShortcut,
   CreateWindowsShortcut, CreateWineLinuxLaunchers and their helpers). The
   form's settings come in as a TDesktopIntegrationOptions, so nothing here
   needs TForm1 or its g record; the one thing that still lives on the form,
   extracting filey64.png from the embedded source zip, is handed in as a
   method pointer.
============================================================================== }

unit uDesktopIntegration;

{$mode objfpc}
{$LONGSTRINGS ON}
{$H+}

interface

uses
  Classes;

type
  // TResourceExtractor.ExtractFile (uResourceExtractor): extracts AFileName
  // from the embedded source zip into OpPath. True if it is there afterwards.
  TExtractSourceFileFunc = function(const AFileName: String;
    AOnlyIfMissing: Boolean): Boolean of object;

  // The parts of TForm1.g these routines read, plus the icon extractor.
  TDesktopIntegrationOptions = record
    AppImagePath, OpPath: String;
    IsAppImage, IsCreateDesktopShortcut, IsCreateMenuEntry, IsLinux,
    IsWindows, IsWine: Boolean;
    ExtractSourceFile: TExtractSourceFileFunc;
  end;

// Creates (or repairs) whatever launchers this platform uses and the options
// ask for. Under Wine, AStatus is cleared and gets one "what=outcome" line
// per launcher (written, up to date, or why not) for About > Info; it is
// left alone everywhere else.
procedure CreateDesktopShortcut(const Opt: TDesktopIntegrationOptions;
  AStatus: TStrings);

// True when this copy runs as a packaged app (installed from the Microsoft
// Store, or any MSIX package). Always False outside Windows.
function RunningAsStoreApp: Boolean;

implementation

uses
  {$IFDEF WINDOWS}ActiveX, ComObj, ShlObj, Windows,{$ENDIF}
  DOS, FileUtil, Forms, LazFileUtils, LazUTF8, SysUtils, uManagedUtils,
  uUtils, uRunEx;

{$IFDEF UNIX}
// FindDefaultExecutablePath, with any exception logged and turned into ''.
function FindExecutableQuiet(const FileName: String): String;
begin
  Result := '';
  try
    Result := FindDefaultExecutablePath(FileName);
  except
    on E: Exception do
    begin
      LogError(sb(['Error finding executable: ', FileName]), E);
      Result := '';
    end;
  end;
end;
{$ENDIF}

// AArg written as one argument of a .desktop file's Exec= key, following
// the Desktop Entry Specification: quoted if it contains a reserved
// character (a space, most often), with ", `, $ and \ backslash-escaped
// inside the quotes. The key's value is then a string in its own right,
// where \ is itself escaped, and a literal % must be written %%.
function DesktopExecQuote(const AArg: String): String;
const
  RESERVED = [' ', #9, #10, '"', '''', '\', '>', '<', '~', '|', '&', ';',
    '$', '*', '?', '#', '(', ')', '`'];
var
  c: Char;
  bQuote: Boolean = False;
begin
  // Byte-wise is safe for UTF-8: every reserved character is ASCII, and no
  // byte of a multi-byte character is below $80.
  for c in AArg do
    if c in RESERVED then
    begin
      bQuote := True;
      Break;
    end;
  if bQuote then
  begin
    Result := '"';
    for c in AArg do
    begin
      if c in ['"', '`', '$', '\'] then Result := Result + '\';
      Result := Result + c;
    end;
    Result := Result + '"';
  end
  else
    Result := AArg;
  Result := StringReplace(Result, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '%', '%%', [rfReplaceAll]);
end;
// DesktopExecQuote (above) is outside the UNIX block: under Wine,
// CreateWineLinuxLaunchers writes Linux launchers with it too.

{$IFDEF UNIX}
// The program an Exec= value runs: the reverse of DesktopExecQuote, for its
// first argument only.
function DesktopExecProgram(const AValue: String): String;
var
  i: Integer;
  s: String;
begin
  Result := '';
  s := StringReplace(Trim(AValue), '\\', '\', [rfReplaceAll]);
  if s = '' then Exit;
  if s[1] = '"' then
  begin
    i := 2;
    while i <= Length(s) do
    begin
      if s[i] = '\' then
      begin
        Inc(i);
        if i <= Length(s) then Result := Result + s[i];
      end
      else if s[i] = '"' then Break
      else
        Result := Result + s[i];
      Inc(i);
    end;
  end
  else
  begin
    i := Pos(' ', s);
    if i > 0 then Result := Copy(s, 1, i - 1)
    else
      Result := s;
  end;
  Result := StringReplace(Result, '%%', '%', [rfReplaceAll]);
end;

// True if the launcher AFileName exists and still starts a program that is
// there. A launcher written by an AppImage run before this fix points into
// /tmp/.mount_xxxx, which is gone once filey exits; one pointing at an
// AppImage that was since moved or deleted is just as dead.
function DesktopLauncherWorks(const AFileName: String): Boolean;
var
  i: Integer;
  sLine, sProgram: String;
  SL: TSmartStrings;
begin
  Result := False;
  if not FileExists(AFileName) then Exit;
  try
    SL.Value.LoadFromFile(AFileName);
  except
    on E: Exception do
    begin
      LogError('DesktopLauncherWorks: could not read ' + AFileName, E);
      Exit;
    end;
  end;
  for i := 0 to SL.Value.Count - 1 do
  begin
    sLine := Trim(SL.Value[i]);
    if Pos('Exec=', sLine) <> 1 then Continue;
    sProgram := DesktopExecProgram(Copy(sLine, 6, MaxInt));
    if sProgram = '' then Exit(False);
    // A bare name ("filey") is looked up on PATH, as the desktop would.
    if Pos('/', sProgram) = 0 then
      Exit(FindDefaultExecutablePath(sProgram) <> '');
    Exit(FileExists(sProgram));
  end;
end;

// The user's desktop folder. Not always ~/Desktop: it follows the
// language the account was set up in (~/Schreibtisch, ~/Bureau, ...), and
// xdg-user-dir knows which. It answers $HOME when no desktop folder is
// configured at all.
function LinuxDesktopDir: String;
var
  iExit: Integer;
  sHome: String;
  SL: TSmartStrings;
begin
  sHome := ExcludeTrailingPathDelimiter(GetEnvironmentVariable('HOME'));
  Result := '';
  if FindDefaultExecutablePath('xdg-user-dir') <> '' then
  begin
    SL.Value.Text := Trim(RunEx('xdg-user-dir', ['DESKTOP'], iExit));
    if (iExit = 0) and (SL.Value.Count > 0) then
      Result := ExcludeTrailingPathDelimiter(Trim(SL.Value[0]));
  end;
  if (Result = '') or (Result = sHome) then
    Result := CombinePath(sHome, 'Desktop');
end;

// Where per-user application-menu entries go: $XDG_DATA_HOME/applications,
// which is ~/.local/share/applications unless XDG_DATA_HOME says otherwise.
// Every desktop (KDE, GNOME, XFCE, Cinnamon, MATE, LXQt...) reads it and
// watches it, so a new entry shows up in the menu without logging out.
function LinuxMenuEntryDir: String;
var
  sData: String;
begin
  sData := Trim(GetEnvironmentVariable('XDG_DATA_HOME'));
  // The spec says a relative XDG_DATA_HOME is invalid and must be ignored.
  if (sData = '') or (sData[1] <> '/') then
    sData := CombinePath(CombinePath(GetEnvironmentVariable('HOME'),
      '.local'), 'share');
  Result := CombinePath(sData, 'applications');
end;

// Creates (or repairs) filey's Linux launchers: the desktop icon
// (Opt.IsCreateDesktopShortcut) and the application-menu entry
// (Opt.IsCreateMenuEntry). Both are the same Desktop Entry file, written to
// two places under the same name, filey.desktop - the menu entry's file
// name is its desktop file ID, which is how the desktop matches it to the
// running window and remembers it in favourites.
procedure CreateLinuxShortcut(const Opt: TDesktopIntegrationOptions);
//lowercase "f" filey shortcut in Linux
var
  IconName, sExe, SourceIcon: String;

  // The Desktop Entry for sExe, as lines.
  procedure BuildEntry(st: TStrings);
  var
    sExeEsc: String;
  begin
    // Key values escape '\' as '\\' (Desktop Entry spec, "Possible value
    // types"); Exec= has its own, stricter quoting (DesktopExecQuote).
    sExeEsc := StringReplace(sExe, '\', '\\', [rfReplaceAll]);
    st.Add('[Desktop Entry]');
    // Version= is the Desktop Entry Specification version this file
    // follows, not filey's version (it used to be given filey's
    // FileVersion).
    st.Add('Version=1.0');
    st.Add('Type=Application');
    st.Add(sb(['Name=', efn(Application.ExeName)]));
    st.Add('GenericName=filey - Rename TV show files consistently');
    st.Add('Comment=Rename TV show files consistently');
    st.Add(sb(['Icon=', StringReplace(IconName, '\', '\\', [rfReplaceAll])]));
    st.Add(sb(['Path=', StringReplace(ExcludeTrailingPathDelimiter(
      ExtractFilePath(sExe)), '\', '\\', [rfReplaceAll])]));
    // TryExec: if the program is deleted, menus hide the entry instead of
    // offering one that does nothing. (filey also rewrites a dead entry
    // the next time it runs from somewhere else - see DesktopLauncherWorks.)
    st.Add('TryExec=' + sExeEsc);
    st.Add(sb(['Exec=', DesktopExecQuote(sExe)]));
    st.Add('Terminal=false');
    // One main category only: with two (it used to say Utility;AudioVideo;)
    // menus list the entry twice. FileTools is the additional category for
    // file managers and renamers; Video in Keywords still finds it.
    st.Add('Categories=Utility;FileTools;');
    st.Add('Keywords=rename;TV;episode;series;video;mkv;');
  end;

  // Writes the entry to ATarget unless a working one is already there.
  // True if it was written.
  function WriteEntry(const ATarget, AWhat: String): Boolean;
  var
    st: TSmartStrings;
  begin
    Result := False;
    // A launcher that works is left alone - the user may have edited it.
    // One whose program is gone is replaced.
    if DesktopLauncherWorks(ATarget) then Exit;
    if FileExists(ATarget) then
      DebugLog(sb(['CreateLinuxShortcut: replacing ', AWhat,
        ' with a missing program: ', ATarget]));
    BuildEntry(st.Value);
    try
      st.Value.SaveToFile(ATarget);
    except
      on E: Exception do
      begin
        LogError(sb(['CreateLinuxShortcut: could not write ', AWhat, ' ',
          ATarget]), E);
        Exit;
      end;
    end;
    DebugLog(sb(['CreateLinuxShortcut: wrote ', AWhat, ' ', ATarget, ' -> ',
      sExe]));
    Result := True;
  end;

  procedure MakeDesktopLauncher;
  var
    DesktopDir, TargetName: String;
    iExit: Integer;
  begin
    DesktopDir := LinuxDesktopDir;
    if not DirectoryExists(DesktopDir) then
    begin
      // Not created: a desktop folder that doesn't exist isn't shown as a
      // desktop anyway (some desktop environments have none).
      DebugLog('CreateLinuxShortcut: no desktop folder at ' + DesktopDir);
      Exit;
    end;
    TargetName := CombinePath(DesktopDir,
      efnOnly(Application.ExeName) + '.desktop');
    if not WriteEntry(TargetName, 'desktop launcher') then Exit;
    // Desktop icons, unlike menu entries, must be executable and (on GNOME
    // and others using gio) marked trusted before they will launch.
    // TargetName is passed as its own argument, so spaces in $HOME are
    // safe.
    if FindExecutableQuiet('gio') <> '' then
      RunEx('gio', ['set', TargetName, 'metadata::trusted', 'true'], iExit);
    RunEx('chmod', ['a+x', TargetName], iExit);
  end;

  procedure MakeMenuEntry;
  var
    MenuDir: String;
  begin
    MenuDir := LinuxMenuEntryDir;
    if not ForceDirectories(MenuDir) then
    begin
      LogError('CreateLinuxShortcut: could not create ' + MenuDir);
      Exit;
    end;
    // Menus need neither the executable bit nor gio's "trusted" mark, and
    // every desktop notices a new file here by itself.
    WriteEntry(CombinePath(MenuDir, efnOnly(Application.ExeName) +
      '.desktop'), 'menu entry');
  end;

begin
  if not Opt.IsLinux then Exit;
  if not (Opt.IsCreateDesktopShortcut or Opt.IsCreateMenuEntry) then Exit;

  // From an AppImage, Application.ExeName is inside the temporary
  // /tmp/.mount_xxxx folder, which disappears when filey exits; the
  // launchers must start the .AppImage file itself.
  if Opt.IsAppImage then sExe := Opt.AppImagePath
  else
    sExe := Application.ExeName;

  IconName := CombinePath(CombinePath(
    CombinePath(CombinePath(GetEnv('HOME'), '.local'), 'share'), 'icons'),
    'filey64.png');
  Opt.ExtractSourceFile('filey64.png', False);
  SourceIcon := CombinePath(Opt.OpPath, 'filey64.png');
  if (not FileExists(IconName)) and FileExists(SourceIcon) then
    CopyFileForceDir(SourceIcon, IconName);

  if Opt.IsCreateDesktopShortcut then MakeDesktopLauncher;
  if Opt.IsCreateMenuEntry then MakeMenuEntry;
end;
{$ENDIF}

{$IFDEF WINDOWS}
type
  // kernel32 GetCurrentPackageFullName (Windows 8 and later).
  TGetCurrentPackageFullName = function(var ALength: UINT32;
    AName: PWideChar): LONG; stdcall;
{$ENDIF}

function RunningAsStoreApp: Boolean;
{$IFDEF WINDOWS}
const
  APPMODEL_ERROR_NO_PACKAGE = 15700;
var
  GetName: TGetCurrentPackageFullName;
  Len: UINT32;
begin
  // Asked with no buffer: a packaged process gets ERROR_INSUFFICIENT_BUFFER
  // and the length, any other APPMODEL_ERROR_NO_PACKAGE (Wine too). Windows
  // 7 has no such function, and nothing there is packaged.
  Pointer(GetName) := GetProcAddress(GetModuleHandle('kernel32.dll'),
    'GetCurrentPackageFullName');
  if not Assigned(GetName) then Exit(False);
  Len := 0;
  Result := GetName(Len, nil) <> APPMODEL_ERROR_NO_PACKAGE;
end;
{$ELSE}
begin
  Result := False;
end;
{$ENDIF}

{$IFDEF WINDOWS}//Uppercase "F" Filey for Windows/Wine shortcuts
procedure CreateWindowsShortcut(const Opt: TDesktopIntegrationOptions);
const
  // Referenced by literal value rather than the ActiveX unit's named
  // constant, since the exact identifier (RPC_E_CHANGEDMODE vs.
  // RPC_E_CHANGED_MODE) varies across FPC RTL versions - the HRESULT
  // value itself is stable and documented by Microsoft.
  LOCAL_RPC_E_CHANGED_MODE = HResult($80010106);
var
  AppDataPath: array[0..MaxPathLen] of char = #0; //Allocate memory
  CommonDesktopPath: array[0..MaxPathLen] of char = #0; //Allocate memory
  COMInitialized: Boolean = False;
  HR: HResult;
  IObject: IUnknown = nil;
  IPFile: IPersistFile = nil;
  ISLink: IShellLink = nil;
  TargetName: String;
  //WideString used here to meet COM API's UTF-16 requirement (IPersistFile.Save)
  LinkName, PublicLinkName: WideString;
begin
  // Real Windows only: CreateDesktopShortcut sends Wine to
  // CreateWineLinuxLaunchers instead. Never in a Store install: the
  // shortcut would name filey.exe inside WindowsApps, which it cannot be
  // started from (see the unit header).
  if Opt.IsWine or not Opt.IsCreateDesktopShortcut or RunningAsStoreApp then
    Exit;
  TargetName := Application.ExeName;

  // CreateComObject requires this thread's COM apartment to already be
  // initialized. Real Windows often masks a missing CoInitialize call,
  // because some other part of the process (LCL widgetset setup, a common
  // dialog, etc.) has frequently already initialized COM as a side effect
  // - but that's not guaranteed, and Wine's ole32 implementation is far
  // less forgiving about it: CreateComObject on an uninitialized apartment
  // can hand back a null/invalid interface instead of cleanly raising
  // EOleSysError, and the "as IShellLink" cast immediately below then
  // dereferences that pointer, which is an AV. Always initialize
  // explicitly rather than relying on incidental prior initialization.
  HR := CoInitializeEx(nil, COINIT_APARTMENTTHREADED or
    COINIT_DISABLE_OLE1DDE);
  // RPC_E_CHANGED_MODE means COM is already initialized on this thread in
  // a different concurrency model - still safely usable, so don't treat
  // it as failure and don't pair it with a CoUninitialize we don't own.
  COMInitialized := (HR = S_OK) or (HR = S_FALSE);
  if not (COMInitialized or (HR = LOCAL_RPC_E_CHANGED_MODE)) then
  begin
    LogError(sb(['CreateWindowsShortcut: CoInitializeEx failed (HRESULT=0x',
      IntToHex(HR, 8), '), skipping desktop shortcut creation']));
    Exit;
  end;

  try
    IObject := CreateComObject(CLSID_ShellLink);
    if not Assigned(IObject) then
    begin
      LogError('CreateWindowsShortcut: CreateComObject returned nil, ' +
        'skipping desktop shortcut creation');
      Exit;
    end;
    ISLink := IObject as IShellLink;
    IPFile := IObject as IPersistFile;
    ISLink.SetPath(PChar(TargetName));
    ISLink.SetWorkingDirectory(PChar(ExtractFilePath(TargetName)));
    //to store the path
    AppDataPath := '';
    SHGetSpecialFolderPath(0, AppDataPath, CSIDL_DESKTOP, False);
    CommonDesktopPath := '';
    SHGetSpecialFolderPath(0, CommonDesktopPath,
      CSIDL_COMMON_DESKTOPDIRECTORY, False);
    LinkName := UTF8ToUTF16(CombinePath(AppDataPath,
      Application.Title + '.lnk'));
    PublicLinkName := UTF8ToUTF16(CombinePath(CommonDesktopPath,
      Application.Title + '.lnk'));
    // Created unless the user's or the all-users desktop already has one.
    if (not FileExists(UTF8Encode(LinkName))) and
      (not FileExists(UTF8Encode(PublicLinkName))) then
      IPFile.Save(PWChar(LinkName), False);
  finally
    // Release the interfaces before uninitializing COM - if the apartment
    // is torn down first, these interface variables would try to call
    // through to a Release() on a dead apartment when they go out of
    // scope.
    IPFile := nil;
    ISLink := nil;
    IObject := nil;
    if COMInitialized then CoUninitialize;
  end;
end;

// Under Wine, filey.exe is only useful to the user if the Linux desktop can
// start it, so this writes the Linux launchers itself - a desktop icon
// (Opt.IsCreateDesktopShortcut) and an application-menu entry
// (Opt.IsCreateMenuEntry) - instead of saving a .lnk and leaving it to
// winemenubuilder, as this used to.

// Why not the .lnk any more:
// - Wine looks file names up case-insensitively, so the old "is
//   Filey.desktop already on the desktop?" test also matched the native
//   Linux build's own filey.desktop, and then no .lnk was ever saved.
// - winemenubuilder's launcher starts the .lnk itself (through start.exe),
//   so deleting the .lnk as "redundant" afterwards broke that launcher.

// The file is named Filey-Wine.desktop, which no other name it might meet
// matches even ignoring case - a file written from inside Wine as
// "Filey.desktop" would have overwritten the native build's filey.desktop.
// It is rewritten only when its contents would change (filey.exe moved,
// another Wine prefix), so a launcher that is up to date is left alone.
procedure CreateWineLinuxLaunchers(const Opt: TDesktopIntegrationOptions;
  AStatus: TStrings);
type
  // Wine's own exports from kernel32.dll: both return strings allocated on
  // the process heap, which the caller frees with HeapFree. Unix paths are
  // UTF-8.
  TWineGetUnixFileName = function(ADosName: PWideChar): PAnsiChar; cdecl;
  TWineGetDosFileName = function(AUnixName: PAnsiChar): PWideChar; cdecl;
const
  LAUNCHER_FILE_NAME = 'Filey-Wine.desktop';
  // The About > Info row names written to AStatus.
  WHAT_ALL = 'Wine launchers';
  WHAT_DESKTOP = 'Wine desktop launcher';
  WHAT_MENU = 'Wine menu entry';
var
  hKernel: HMODULE;
  sDataHome, sDesktopDir, sExeUnix, sHome, sIconUnix, sMenuDir,
  sMenuDirDos, sPrefix, sWhyNot: String;
  WineToUnix: TWineGetUnixFileName;
  UnixToWine: TWineGetDosFileName;
  Wanted: TSmartStrings;

  // The Unix path Wine maps ADosName to, or ''.
  function ToUnix(const ADosName: String): String;
  var
    p: PAnsiChar;
    r: RawByteString = '';
    ws: UnicodeString;
  begin
    Result := '';
    ws := UTF8Decode(ADosName);
    p := WineToUnix(PWideChar(ws));
    if p = nil then Exit;
    try
      SetLength(r, StrLen(p));
      if Length(r) > 0 then Move(p^, r[1], Length(r));
      SetCodePage(r, CP_UTF8, False);
      Result := r;
    finally
      HeapFree(GetProcessHeap, 0, p);
    end;
  end;

  // The Windows path (e.g. Z:\home\...) for the Unix path AUnixName, or ''.
  function ToDos(const AUnixName: String): String;
  var
    p: PWideChar;
    u: UTF8String;
  begin
    Result := '';
    if AUnixName = '' then Exit;
    u := AUnixName;
    p := UnixToWine(PAnsiChar(u));
    if p = nil then Exit;
    try
      Result := UTF8Encode(UnicodeString(p));
    finally
      HeapFree(GetProcessHeap, 0, p);
    end;
  end;

  function UnixTrimSlash(const APath: String): String;
  begin
    Result := APath;
    while (Length(Result) > 1) and (Result[Length(Result)] = '/') do
      SetLength(Result, Length(Result) - 1);
  end;

  // CombinePath can't join these: this is the Windows build, so it would
  // use '\' - and ExtractFileDir would also split at the ':' in a Wine
  // "dosdevices/c:" path. Unix paths here are joined and split on '/'
  // only; '/' is ASCII, so byte-wise is UTF-8 safe.
  function UnixPathJoin(const ADir, AName: String): String;
  begin
    Result := UnixTrimSlash(ADir);
    if (Result = '') or (Result[Length(Result)] <> '/') then
      Result := Result + '/';
    Result := Result + AName;
  end;

  function UnixParentDir(const APath: String): String;
  var
    i: Integer;
  begin
    Result := UnixTrimSlash(APath);
    i := LastDelimiter('/', Result);
    if i <= 1 then Exit('/');
    Result := Copy(Result, 1, i - 1);
  end;

  // wine_get_unix_file_name answers through the prefix's drive links:
  // "/home/mark/.wine/dosdevices/z:/home/mark" for Z:\home\mark. That works,
  // but is no path to show anyone or to write into a launcher. When the
  // drive's real folder can be confirmed - "/" for the usual Z:, and
  // "<prefix>/drive_c" for C: - the link is replaced by it. Wine confirms
  // it: it maps a folder to a drive letter by comparing the folders
  // themselves, so the drive's real root comes back as exactly "X:\".
  function TidyUnixPath(const APath: String): String;
  var
    i, j: Integer;
    sDrive, sPrefixHere, sRest: String;
  begin
    Result := APath;
    i := Pos('/dosdevices/', APath);
    if i <= 1 then Exit;
    j := i + Length('/dosdevices/'); // the drive letter
    if (Length(APath) < j + 1) or (APath[j + 1] <> ':') then Exit;
    sDrive := UpCase(APath[j]) + ':\';
    sRest := Copy(APath, j + 2, MaxInt); // '' or '/...'
    if SameText(ToDos('/'), sDrive) then
    begin
      if sRest = '' then Exit('/');
      Exit(sRest);
    end;
    sPrefixHere := Copy(APath, 1, i - 1);
    if SameText(ToDos(UnixPathJoin(sPrefixHere, 'drive_c')), sDrive) then
      Exit(UnixPathJoin(sPrefixHere, 'drive_c') + sRest);
  end;

  // Creates the Windows-path folder ADosDir and any missing parents. ''
  // when it is there afterwards, else why not, with Windows' own error.
  // (Used instead of ForceDirectories, which only says False.)
  function MakeDosDir(const ADosDir: String): String;
  const
    ERROR_ALREADY_EXISTS_CODE = 183;
  var
    iErr: Integer;
    sDir, sParent: String;
  begin
    Result := '';
    sDir := ExcludeTrailingPathDelimiter(ADosDir);
    if (sDir = '') or DirectoryExists(sDir) then Exit;
    sParent := ExtractFileDir(sDir);
    if (sParent <> '') and (sParent <> sDir) then
    begin
      Result := MakeDosDir(sParent);
      if Result <> '' then Exit;
    end;
    if CreateDir(sDir) then Exit;
    iErr := GetLastOSError;
    // Already there after all (DirectoryExists said otherwise): carry on,
    // and let writing the file say whether it can be used.
    if iErr = ERROR_ALREADY_EXISTS_CODE then Exit;
    Result := sb([sDir, ': ', SysErrorMessage(iErr), ' (code ', iErr, ')']);
  end;

  // The Wine prefix (WINEPREFIX, ~/.wine by default). $WINEPREFIX is
  // usually unset for the default prefix, so otherwise it is worked out
  // from where Wine keeps drive C:, which is "<prefix>/dosdevices/c:" (a
  // link to "<prefix>/drive_c").
  function FindWinePrefix: String;
  var
    i: Integer;
    sDriveC: String;
  begin
    Result := UnixTrimSlash(Trim(GetEnvironmentVariable('WINEPREFIX')));
    if (Result <> '') and (Result[1] = '/') then Exit;
    Result := '';
    sDriveC := UnixTrimSlash(ToUnix('C:\'));
    if sDriveC = '' then Exit;
    i := Pos('/dosdevices/', sDriveC);
    if i > 1 then Exit(Copy(sDriveC, 1, i - 1));
    if Copy(sDriveC, LastDelimiter('/', sDriveC) + 1, MaxInt) = 'drive_c' then
      Exit(UnixParentDir(sDriveC));
  end;

  // The user's Linux home folder. Wine does NOT pass $HOME on to Windows
  // programs; it sets WINEHOMEDIR instead, as a Windows NT path
  // ("\??\Z:\home\mark", or "\??\unix\home\mark"), which Wine can turn
  // back into the Unix path. '' if no way works.
  function FindLinuxHome: String;
  var
    sName, sValue: String;
  begin
    sValue := Trim(GetEnvironmentVariable('WINEHOMEDIR'));
    if Pos('\??\', sValue) = 1 then
    begin
      // \??\ is the NT form of the \\?\ prefix Win32 path functions take.
      Result := UnixTrimSlash(ToUnix('\\?\' + Copy(sValue, 5, MaxInt)));
      if (Result <> '') and (Result[1] = '/') then Exit;
    end
    else if sValue <> '' then
    begin
      Result := UnixTrimSlash(ToUnix(sValue));
      if (Result <> '') and (Result[1] = '/') then Exit;
    end;
    // Some setups do pass HOME through unchanged.
    Result := UnixTrimSlash(Trim(GetEnvironmentVariable('HOME')));
    if (Result <> '') and (Result[1] = '/') then Exit;
    // /home/<Linux user name>, if that folder is there. Wine provides the
    // Linux user name as WINEUSERNAME.
    sName := Trim(GetEnvironmentVariable('WINEUSERNAME'));
    if sName = '' then sName := Trim(GetEnvironmentVariable('USERNAME'));
    if sName <> '' then
    begin
      Result := UnixPathJoin('/home', sName);
      if DirectoryExists(ToDos(Result)) then Exit;
    end;
    // A prefix inside /home/<user>/ (the usual ~/.wine) gives it away.
    Result := '';
    if Pos('/home/', sPrefix) = 1 then
    begin
      sValue := Copy(sPrefix, Length('/home/') + 1, MaxInt);
      if Pos('/', sValue) > 0 then
        Result := UnixPathJoin('/home', Copy(sValue, 1, Pos('/', sValue) - 1));
    end;
  end;

  // The user's desktop folder, the way xdg-user-dir finds it (which can't
  // be run from here): XDG_DESKTOP_DIR in user-dirs.dirs, else ~/Desktop.
  // '' when that is $HOME itself, which means "no desktop".
  function LinuxDesktopDirFromWine: String;
  var
    i: Integer;
    sConfig, sFile, sLine, sValue: String;
    SL: TSmartStrings;
  begin
    Result := UnixPathJoin(sHome, 'Desktop');
    sConfig := Trim(GetEnvironmentVariable('XDG_CONFIG_HOME'));
    if (sConfig = '') or (sConfig[1] <> '/') then
      sConfig := UnixPathJoin(sHome, '.config');
    sFile := ToDos(UnixPathJoin(sConfig, 'user-dirs.dirs'));
    if (sFile <> '') and FileExists(sFile) then
    try
      SL.Value.LoadFromFile(sFile);
      for i := 0 to SL.Value.Count - 1 do
      begin
        sLine := Trim(SL.Value[i]);
        if Pos('XDG_DESKTOP_DIR=', sLine) <> 1 then Continue;
        sValue := Trim(Copy(sLine, Length('XDG_DESKTOP_DIR=') + 1, MaxInt));
        if (Length(sValue) >= 2) and (sValue[1] = '"') and
          (sValue[Length(sValue)] = '"') then
          sValue := Copy(sValue, 2, Length(sValue) - 2);
        sValue := StringReplace(sValue, '$HOME', UnixTrimSlash(sHome),
          [rfReplaceAll]);
        if (sValue <> '') and (sValue[1] = '/') then
          Result := UnixTrimSlash(sValue);
        Break;
      end;
    except
      on E: Exception do
        DebugLog('CreateWineLinuxLaunchers: could not read ' + sFile +
          ': ' + E.Message);
    end;
    if UnixTrimSlash(Result) = UnixTrimSlash(sHome) then Result := '';
  end;

  // Desktop Entry values escape '\' as '\\' (see CreateLinuxShortcut).
  function EntryValue(const AValue: String): String;
  begin
    Result := StringReplace(AValue, '\', '\\', [rfReplaceAll]);
  end;

  procedure BuildEntry(st: TStringList);
  begin
    // A .desktop file must use LF line ends: GLib's parser would keep a
    // Windows CR as part of every value, including Exec=.
    st.LineBreak := #10;
    st.Add('[Desktop Entry]');
    st.Add('Version=1.0');
    st.Add('Type=Application');
    st.Add(sb(['Name=', Application.Title, ' (Wine)']));
    st.Add(sb(['GenericName=', Application.Title,
      ' - Rename TV show files consistently (Windows build, via Wine)']));
    st.Add('Comment=Rename TV show files consistently');
    if sIconUnix <> '' then st.Add('Icon=' + EntryValue(sIconUnix));
    st.Add('Path=' + EntryValue(UnixParentDir(sExeUnix)));
    // Hidden by menus if Wine is uninstalled, instead of doing nothing.
    st.Add('TryExec=wine');
    st.Add(sb(['Exec=env ', DesktopExecQuote('WINEPREFIX=' + sPrefix),
      ' wine ', DesktopExecQuote(sExeUnix)]));
    st.Add('Terminal=false');
    // Lets the desktop group filey's window under this launcher.
    st.Add('StartupWMClass=' + LowerCase(ExtractFileName(Application.ExeName)));
    st.Add('Categories=Utility;FileTools;');
    st.Add('Keywords=rename;TV;episode;series;video;mkv;wine;');
  end;

  // Adds one outcome to AStatus (an About > Info row: AWhat in
  // the left column, AText in the right) and to the logs: error.log when
  // AIsError, else debug.log. The row is cut to the column's width; the
  // log keeps all of it.
  procedure Note(const AWhat, AText: String; AIsError: Boolean);
  begin
    AStatus.Add(AWhat + '=' + AText);
    if AIsError then
      LogError(sb(['CreateWineLinuxLaunchers: ', AWhat, ': ', AText]))
    else
      DebugLog(sb(['CreateWineLinuxLaunchers: ', AWhat, ': ', AText]));
  end;

  // Writes Wanted to AUnixFile unless it already holds exactly that.
  procedure WriteLauncher(const AUnixFile, AWhat: String);
  var
    Existing: TSmartStrings;
    sDos: String;
  begin
    sDos := ToDos(AUnixFile);
    if sDos = '' then
    begin
      Note(AWhat, 'NOT written: Wine has no Windows path for ' + AUnixFile,
        True);
      Exit;
    end;
    if FileExists(sDos) then
    try
      Existing.Value.LineBreak := #10;
      Existing.Value.LoadFromFile(sDos);
      if Existing.Value.Text = Wanted.Value.Text then
      begin
        Note(AWhat, 'up to date: ' + AUnixFile, False);
        Exit;
      end;
    except
      on E: Exception do
        DebugLog('CreateWineLinuxLaunchers: could not read ' + AUnixFile +
          ': ' + E.Message);
    end;
    try
      Wanted.Value.SaveToFile(sDos);
      // Read back, so "written" is only ever reported for a file that is
      // really there.
      if FileExists(sDos) then
        Note(AWhat, 'written: ' + AUnixFile, False)
      else
        Note(AWhat, sb(['NOT written (no error, but ', sDos,
          ' is not there afterwards)']), True);
    except
      on E: Exception do
        Note(AWhat, sb(['NOT written: ', E.Message, ' (', AUnixFile, ' = ',
          sDos, ')']), True);
    end;
  end;

begin
  if not Opt.IsWine then Exit;
  AStatus.Clear;
  if not (Opt.IsCreateDesktopShortcut or Opt.IsCreateMenuEntry) then
  begin
    Note(WHAT_ALL, 'none made: IsCreateDesktopShortcut and ' +
      'IsCreateMenuEntry are both off in the ini file', False);
    Exit;
  end;
  hKernel := GetModuleHandle('kernel32.dll');
  if hKernel <> 0 then
  begin
    Pointer(WineToUnix) := GetProcAddress(hKernel, 'wine_get_unix_file_name');
    Pointer(UnixToWine) := GetProcAddress(hKernel, 'wine_get_dos_file_name');
  end
  else
  begin
    WineToUnix := nil;
    UnixToWine := nil;
  end;
  if not (Assigned(WineToUnix) and Assigned(UnixToWine)) then
  begin
    Note(WHAT_ALL, 'none made: wine_get_unix_file_name/' +
      'wine_get_dos_file_name not found in kernel32.dll', True);
    Exit;
  end;

  sPrefix := FindWinePrefix;
  sExeUnix := TidyUnixPath(ToUnix(Application.ExeName));
  sHome := TidyUnixPath(FindLinuxHome);
  if (sExeUnix = '') or (sPrefix = '') or (sPrefix = '/') or (sHome = '') then
  begin
    Note(WHAT_ALL, sb(['none made: Linux paths unknown (home="', sHome,
      '", prefix="', sPrefix, '", exe="', sExeUnix, '", WINEHOMEDIR="',
      GetEnvironmentVariable('WINEHOMEDIR'), '")']), True);
    Exit;
  end;

  sIconUnix := '';
  if Opt.ExtractSourceFile('filey64.png', False) then
    sIconUnix := TidyUnixPath(ToUnix(CombinePath(Opt.OpPath,
      'filey64.png')));
  BuildEntry(Wanted.Value);

  if Opt.IsCreateDesktopShortcut then
  begin
    sDesktopDir := LinuxDesktopDirFromWine;
    if (sDesktopDir <> '') and DirectoryExists(ToDos(sDesktopDir)) then
      // Not made executable or "trusted" from here - Wine can't run chmod
      // or gio. GNOME asks once (right-click > Allow Launching); KDE and
      // XFCE ask on first launch.
      WriteLauncher(UnixPathJoin(sDesktopDir, LAUNCHER_FILE_NAME),
        WHAT_DESKTOP)
    else
      Note(WHAT_DESKTOP, sb(['NOT written: no desktop folder at "',
        sDesktopDir, '" (', ToDos(sDesktopDir), ')']), True);
  end
  else
    Note(WHAT_DESKTOP, 'off (IsCreateDesktopShortcut=0 in the ini file)',
      False);

  if Opt.IsCreateMenuEntry then
  begin
    // $XDG_DATA_HOME/applications, as in LinuxMenuEntryDir. Menus need
    // neither the executable bit nor "trusted", and notice the file by
    // themselves.
    sDataHome := Trim(GetEnvironmentVariable('XDG_DATA_HOME'));
    if (sDataHome = '') or (sDataHome[1] <> '/') then
      sDataHome := UnixPathJoin(UnixPathJoin(sHome, '.local'), 'share');
    sMenuDir := UnixPathJoin(sDataHome, 'applications');
    sMenuDirDos := ToDos(sMenuDir);
    if sMenuDirDos = '' then
      Note(WHAT_MENU, 'NOT written: Wine has no Windows path for ' +
        sMenuDir, True)
    else
    begin
      sWhyNot := MakeDosDir(sMenuDirDos);
      if sWhyNot = '' then
        WriteLauncher(UnixPathJoin(sMenuDir, LAUNCHER_FILE_NAME), WHAT_MENU)
      else
        Note(WHAT_MENU, 'NOT written: could not create ' + sWhyNot, True);
    end;
  end
  else
    Note(WHAT_MENU, 'off (IsCreateMenuEntry=0 in the ini file)', False);
end;
{$ENDIF}

// AStatus is only used under Windows (Wine), so the Linux build would
// otherwise hint that it is unused.
{$PUSH}{$WARN 5024 OFF}
procedure CreateDesktopShortcut(const Opt: TDesktopIntegrationOptions;
  AStatus: TStrings);
begin
  {$IFDEF WINDOWS}
  // Wine first, and by itself: whether IsWindows is also True under Wine
  // is a matter of how uOSDetector reports it, and the launchers that
  // matter there are Linux ones either way.
  if Opt.IsWine then CreateWineLinuxLaunchers(Opt, AStatus)
  else if Opt.IsWindows then CreateWindowsShortcut(Opt);
  {$ENDIF}
  {$IFDEF UNIX}
  if Opt.IsLinux then CreateLinuxShortcut(Opt);
  {$ENDIF}
end;
{$POP}

end.
