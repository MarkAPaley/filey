{ Filey - uWineFonts.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uWineFonts

   Under Wine, Japanese, Korean and Chinese text shows as empty boxes unless
   the font in use has a fallback with those characters. Windows looks for
   one in HKLM\...\FontLink\SystemLink, and Wine does too - but a new Wine
   prefix's entries name Windows fonts (MS UI Gothic, SimSun, Gulim, ...)
   that it doesn't have, even when Linux has a CJK font such as Noto Sans
   CJK installed. EnsureWineCjkFallback adds the installed Linux CJK fonts
   to those entries, the same thing `winetricks cjkfonts` achieves by
   installing the Windows fonts instead.

   Wine reads SystemLink when a program starts, so what this adds is used
   from filey's next start on.
============================================================================== }

unit uWineFonts;

{$mode objfpc}{$H+}

interface

uses
  Classes;

// Call only under Wine. Gives each of AFonts, and the fonts Wine draws
// menus and dialogs with, a fallback to the CJK fonts installed on the
// Linux side, unless it already has a working one. True if it changed the
// registry; AChanged (if given) gets the fonts it changed. False, and no
// change, if no known CJK font is installed. Errors are logged, not raised.
function EnsureWineCjkFallback(const AFonts: array of String;
  AChanged: TStrings = nil): Boolean;

implementation

uses
  {$IFDEF WINDOWS}Registry, Windows,{$ENDIF}
  Forms, SysUtils, uUtils;

{$IFDEF WINDOWS}
type
  TCjkFont = record
    FileName, Family: String;
  end;

const
  SYSTEM_LINK_KEY =
    '\Software\Microsoft\Windows NT\CurrentVersion\FontLink\SystemLink';

  // Linux CJK fonts, as distributions name their files, best first. Wine
  // matches an entry on the file's name (in any font folder) and family,
  // and skips one whose file it doesn't have, so a family that is installed
  // gets every file name it is known by.
  CJK_SANS: array[0..6] of TCjkFont = (
    // Debian, Ubuntu, Arch, openSUSE
    (FileName: 'NotoSansCJK-Regular.ttc'; Family: 'Noto Sans CJK JP'),
    // Fedora (variable font)
    (FileName: 'NotoSansCJK-VF.ttc'; Family: 'Noto Sans CJK JP'),
    // Older packages: one file per language
    (FileName: 'NotoSansCJKjp-Regular.otf'; Family: 'Noto Sans CJK JP'),
    (FileName: 'wqy-microhei.ttc'; Family: 'WenQuanYi Micro Hei'),
    (FileName: 'wqy-zenhei.ttc'; Family: 'WenQuanYi Zen Hei'),
    (FileName: 'DroidSansFallbackFull.ttf'; Family: 'Droid Sans Fallback'),
    (FileName: 'DroidSansFallback.ttf'; Family: 'Droid Sans Fallback'));
  CJK_SERIF: array[0..2] of TCjkFont = (
    (FileName: 'NotoSerifCJK-Regular.ttc'; Family: 'Noto Serif CJK JP'),
    (FileName: 'NotoSerifCJK-VF.ttc'; Family: 'Noto Serif CJK JP'),
    (FileName: 'NotoSerifCJKjp-Regular.otf'; Family: 'Noto Serif CJK JP'));
  CJK_MONO: array[0..2] of TCjkFont = (
    (FileName: 'NotoSansCJK-Regular.ttc'; Family: 'Noto Sans Mono CJK JP'),
    (FileName: 'NotoSansMonoCJK-VF.ttc'; Family: 'Noto Sans Mono CJK JP'),
    (FileName: 'NotoSansMonoCJKjp-Regular.otf';
      Family: 'Noto Sans Mono CJK JP'));

  // What Wine draws menus, dialogs and message boxes with.
  WINE_UI_FONTS: array[0..3] of String = (
    'Tahoma', 'MS Shell Dlg', 'MS Shell Dlg 2', 'Microsoft Sans Serif');

  // Windows CJK fonts that `winetricks cjkfonts` (or a copy from Windows)
  // installs: an entry naming one that is installed already works.
  WINDOWS_CJK_FAMILIES: array[0..15] of String = (
    'MS UI Gothic', 'MS Gothic', 'MS PGothic', 'MS Mincho', 'Meiryo',
    'Meiryo UI', 'Yu Gothic', 'Yu Gothic UI', 'SimSun', 'NSimSun',
    'Microsoft YaHei', 'PMingLiU', 'MingLiU', 'Microsoft JhengHei', 'Gulim',
    'Malgun Gothic');

function IsInstalled(const AFamily: String): Boolean;
begin
  Result := Screen.Fonts.IndexOf(AFamily) >= 0;
end;

// A guess from the name, good enough to pick which CJK style looks least
// out of place beside AFont.
function IsMonoName(const AFont: String): Boolean;
var
  s: String;
begin
  s := LowerCase(AFont);
  Result := (Pos('mono', s) > 0) or (Pos('courier', s) > 0) or
    (Pos('consol', s) > 0) or (Pos('code', s) > 0) or (Pos('fixed', s) > 0);
end;

function IsSerifName(const AFont: String): Boolean;
var
  s: String;
begin
  s := LowerCase(AFont);
  if Pos('sans', s) > 0 then Exit(False);
  Result := (Pos('serif', s) > 0) or (Pos('times', s) > 0) or
    (Pos('georgia', s) > 0) or (Pos('cambria', s) > 0) or
    (Pos('palatino', s) > 0) or (Pos('garamond', s) > 0) or
    (Pos('roman', s) > 0) or (Pos('book', s) > 0);
end;

// The "file,family" entries of AFonts whose family is installed.
procedure AddInstalled(const AFonts: array of TCjkFont; AList: TStrings);
var
  f: TCjkFont;
  s: String;
begin
  for f in AFonts do
    if IsInstalled(f.Family) then
    begin
      s := f.FileName + ',' + f.Family;
      if AList.IndexOf(s) < 0 then AList.Add(s);
    end;
end;

// True if one of AEntries ("file,family") already gives CJK characters:
// one of ours from an earlier run, or an installed Windows CJK font.
function HasWorkingCjkEntry(AEntries: TStrings): Boolean;
var
  sEntry, sFamily, sCjk: String;
  f: TCjkFont;
  i: Integer;
begin
  for sEntry in AEntries do
  begin
    i := Pos(',', sEntry);
    if i = 0 then Continue;
    sFamily := Trim(Copy(sEntry, i + 1, MaxInt));
    for f in CJK_SANS do
      if SameText(sFamily, f.Family) then Exit(True);
    for f in CJK_SERIF do
      if SameText(sFamily, f.Family) then Exit(True);
    for f in CJK_MONO do
      if SameText(sFamily, f.Family) then Exit(True);
    for sCjk in WINDOWS_CJK_FAMILIES do
      if SameText(sFamily, sCjk) and IsInstalled(sCjk) then Exit(True);
  end;
  Result := False;
end;

function EnsureWineCjkFallback(const AFonts: array of String;
  AChanged: TStrings): Boolean;
var
  Reg: TRegistry;
  Fonts, Sans, Serif, Mono, Entries, Added: TStringList;
  sFont: String;

  procedure AddFont(const AName: String);
  var
    s: String;
  begin
    s := Trim(AName);
    // 'default' is the LCL's "whatever the system uses": Wine's UI fonts.
    if (s = '') or SameText(s, 'default') then Exit;
    if Fonts.IndexOf(s) < 0 then Fonts.Add(s);
  end;

  procedure AppendNew(AFrom: TStrings);
  var
    s: String;
  begin
    for s in AFrom do
      if Entries.IndexOf(s) < 0 then Entries.Add(s);
  end;

begin
  Result := False;
  Reg := nil;
  Fonts := TStringList.Create;
  Sans := TStringList.Create;
  Serif := TStringList.Create;
  Mono := TStringList.Create;
  Entries := TStringList.Create;
  Added := TStringList.Create;
  try
    try
      Fonts.CaseSensitive := False;
      AddInstalled(CJK_SANS, Sans);
      AddInstalled(CJK_SERIF, Serif);
      AddInstalled(CJK_MONO, Mono);
      if Sans.Count + Serif.Count + Mono.Count = 0 then
      begin
        DebugLog('EnsureWineCjkFallback: no known CJK font is installed');
        Exit;
      end;
      for sFont in WINE_UI_FONTS do AddFont(sFont);
      AddFont(Screen.MenuFont.Name);
      AddFont(Screen.SystemFont.Name);
      AddFont(Screen.HintFont.Name);
      for sFont in AFonts do AddFont(sFont);

      // The 64-bit view: that's where Wine reads it, for 32-bit programs
      // as well. (In a 32-bit prefix the flag changes nothing.)
      Reg := TRegistry.Create(KEY_READ or KEY_WRITE or KEY_WOW64_64KEY);
      Reg.RootKey := HKEY_LOCAL_MACHINE;
      if not Reg.OpenKey(SYSTEM_LINK_KEY, True) then
      begin
        DebugLog('EnsureWineCjkFallback: could not open SystemLink');
        Exit;
      end;
      for sFont in Fonts do
      begin
        Entries.Clear;
        if Reg.ValueExists(sFont) then
        begin
          // Anything but a list of "file,family" isn't ours to rewrite.
          if Reg.GetDataType(sFont) <> rdMultiString then Continue;
          Reg.ReadStringList(UnicodeString(sFont), Entries, True);
        end;
        if HasWorkingCjkEntry(Entries) then Continue;
        // After the existing entries: Wine passes over those whose font
        // it doesn't have, and one it has stays first, as before.
        if IsMonoName(sFont) then AppendNew(Mono)
        else if IsSerifName(sFont) then AppendNew(Serif);
        AppendNew(Sans);
        Reg.WriteStringList(UnicodeString(sFont), Entries, True);
        Added.Add(sFont);
      end;
      Result := Added.Count > 0;
      if Result then
        DebugLog('EnsureWineCjkFallback: added a CJK fallback to ' +
          Added.CommaText)
      else
        DebugLog('EnsureWineCjkFallback: every font already has one');
      if Assigned(AChanged) then AChanged.Assign(Added);
    except
      on E: Exception do
      begin
        if IsProgrammingError(E) then raise;
        LogError('EnsureWineCjkFallback', E);
      end;
    end;
  finally
    Reg.Free;
    Added.Free;
    Entries.Free;
    Mono.Free;
    Serif.Free;
    Sans.Free;
    Fonts.Free;
  end;
end;

{$ELSE}

function EnsureWineCjkFallback(const AFonts: array of String;
  AChanged: TStrings): Boolean;
begin
  Result := False;
end;

{$ENDIF}

end.
