{ Filey - uLanguage.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uLanguage

   Which language filey's texts are in. The translations are the .po files
   in languages/: filey.<code>.po for uStrings, and the LCL's own
   lclstrconsts.<code>.po (copied from the Lazarus tree this is built with)
   for the LCL's dialog buttons and captions. filey.lpi embeds all of them
   as RCDATA resources, so the one executable carries its translations
   wherever it is copied - ~/.local/bin, the AppImage, Program Files -
   with no languages folder to ship beside it. That is also why this does
   not use LCLTranslator.SetDefaultLang: it only looks for files on disk.

   English is the resourcestrings' own text, so it has no .po file.
   ApplyLanguage starts from it every time (ResetResourceTables), which is
   what lets the Settings > Language menu switch back and forth while filey
   runs; a text missing from a .po, or marked fuzzy there, stays English.

   A new language: put its filey.<code>.po and lclstrconsts.<code>.po in
   languages/, add both to filey.lpi's resources (ResourceName in capitals,
   as Lazarus stores them), and add a row to FILEY_LANGUAGES.
============================================================================== }

unit uLanguage;

{$mode objfpc}{$H+}

interface

const
  // [Main] Language in filey.ini: LANGUAGE_AUTO, or a FILEY_LANGUAGES code.
  LANGUAGE_AUTO = 'auto';
  LANGUAGE_ENGLISH = 'en';

type
  TFileyLanguage = record
    Code: String;       // as in the .po file names: 'de', 'pt_BR'
    NativeName: String; // the menu shows each language in its own words
  end;

const
  // In the order the Settings > Language menu lists them.
  FILEY_LANGUAGES: array[0..12] of TFileyLanguage = (
    (Code: 'de'; NativeName: 'Deutsch'),
    (Code: 'en'; NativeName: 'English'),
    (Code: 'es'; NativeName: 'Español'),
    (Code: 'fr'; NativeName: 'Français'),
    (Code: 'it'; NativeName: 'Italiano'),
    (Code: 'nl'; NativeName: 'Nederlands'),
    (Code: 'pl'; NativeName: 'Polski'),
    (Code: 'pt_BR'; NativeName: 'Português (Brasil)'),
    (Code: 'ru'; NativeName: 'Русский'),
    (Code: 'he'; NativeName: 'עברית'),
    (Code: 'ja'; NativeName: '日本語'),
    (Code: 'ko'; NativeName: '한국어'),
    (Code: 'zh_CN'; NativeName: '简体中文'));

// The FILEY_LANGUAGES code nearest the system's language (LC_ALL,
// LC_MESSAGES or LANG on Linux, the user's locale on Windows), else 'en'.
function SystemLanguage: String;
// A [Main] Language value as the code to use: LANGUAGE_AUTO means
// SystemLanguage; anything unknown, or without an embedded translation,
// means English.
function ResolveLanguage(const ASetting: String): String;
// True for English, and for a code whose filey.<code>.po is embedded.
function HasTranslation(const ACode: String): Boolean;
// Puts every resourcestring into ACode's language. False (and English) if
// ACode's translation could not be loaded.
function ApplyLanguage(const ACode: String): Boolean;
// The code ApplyLanguage last put in place ('en' before the first call).
function CurrentLanguage: String;
// FILEY_LANGUAGES[].NativeName for ACode, or ACode itself if unknown.
function LanguageNativeName(const ACode: String): String;
// True for Japanese, Korean and Chinese: the languages whose text needs a
// CJK font (see uWineFonts).
function IsCjkLanguage(const ACode: String): Boolean;
// True for Hebrew: written right to left, so the window is laid out that
// way while it is the language (TForm1.ApplyTextDirection).
function IsRightToLeftLanguage(const ACode: String): Boolean;

implementation

uses
  // Windows: RT_RCDATA comes from here, not from the RTL (see uCmdLine).
  {$IFDEF WINDOWS}Windows,{$ENDIF}
  Classes, SysUtils, Translations, uUtils;

var
  FCurrentLanguage: String = LANGUAGE_ENGLISH;

function IndexOfLanguage(const ACode: String): Integer;
var
  i: Integer;
begin
  for i := Low(FILEY_LANGUAGES) to High(FILEY_LANGUAGES) do
    if SameText(FILEY_LANGUAGES[i].Code, ACode) then Exit(i);
  Result := -1;
end;

// 'FILEY.PT_BR.PO': the ResourceName filey.lpi gives languages/filey.pt_BR.po.
function ResourceNameFor(const ABaseName, ACode: String): String;
begin
  Result := UpperCase(ABaseName + '.' + ACode + '.po');
end;

function ResourceExists(const AName: String): Boolean;
begin
  Result := FindResource(HInstance, PChar(AName), RT_RCDATA) <> 0;
end;

// The embedded .po AName, or nil if this executable doesn't carry it.
function LoadEmbeddedPO(const AName: String): TPOFile;
var
  Stream: TResourceStream;
begin
  Result := nil;
  if not ResourceExists(AName) then Exit;
  Stream := TResourceStream.Create(HInstance, AName, RT_RCDATA);
  try
    Result := TPOFile.Create(Stream);
  finally
    Stream.Free;
  end;
end;

function SystemLanguage: String;
var
  Id: TLanguageID;
  i: Integer;
begin
  Result := LANGUAGE_ENGLISH;
  Id := GetLanguageID;
  // The full ID first, so zh_CN and pt_BR match as themselves.
  i := IndexOfLanguage(Id.LanguageID);
  if i < 0 then i := IndexOfLanguage(Id.LanguageCode);
  // Portuguese from Portugal is closer to pt_BR than to English. (Chinese
  // outside zh_CN is usually Traditional, which zh_CN is not, so it stays
  // English.)
  if (i < 0) and SameText(Id.LanguageCode, 'pt') then
    i := IndexOfLanguage('pt_BR');
  // Hebrew's old code, which some systems and Java still give.
  if (i < 0) and SameText(Id.LanguageCode, 'iw') then
    i := IndexOfLanguage('he');
  if (i >= 0) and HasTranslation(FILEY_LANGUAGES[i].Code) then
    Result := FILEY_LANGUAGES[i].Code;
end;

function ResolveLanguage(const ASetting: String): String;
var
  i: Integer;
begin
  if (ASetting = '') or SameText(ASetting, LANGUAGE_AUTO) then
    Exit(SystemLanguage);
  i := IndexOfLanguage(ASetting);
  if (i >= 0) and HasTranslation(FILEY_LANGUAGES[i].Code) then
    Result := FILEY_LANGUAGES[i].Code
  else
    Result := LANGUAGE_ENGLISH;
end;

function HasTranslation(const ACode: String): Boolean;
begin
  Result := SameText(ACode, LANGUAGE_ENGLISH) or
    ResourceExists(ResourceNameFor('filey', ACode));
end;

function ApplyLanguage(const ACode: String): Boolean;

  procedure Translate(const AUnitName, ABaseName: String);
  var
    PO: TPOFile;
  begin
    PO := LoadEmbeddedPO(ResourceNameFor(ABaseName, ACode));
    if not Assigned(PO) then
      raise Exception.Create(ResourceNameFor(ABaseName, ACode) +
        ' is not embedded');
    try
      TranslateUnitResourceStrings(AUnitName, PO);
    finally
      PO.Free;
    end;
  end;

var
  iLanguage: Integer;
begin
  // Back to English first: a text the new language lacks must not keep
  // the previous language's version.
  ResetResourceTables;
  FCurrentLanguage := LANGUAGE_ENGLISH;
  if SameText(ACode, LANGUAGE_ENGLISH) then Exit(True);
  iLanguage := IndexOfLanguage(ACode);
  if iLanguage < 0 then
  begin
    LogError('ApplyLanguage: unknown language "' + ACode + '", staying in English');
    Exit(False);
  end;
  try
    Translate('uStrings', 'filey');
    // The LCL's own texts (Yes/No/Cancel, "Confirmation"...): a missing
    // file only leaves those in English.
    if ResourceExists(ResourceNameFor('lclstrconsts', ACode)) then
      Translate('LCLStrConsts', 'lclstrconsts');
    FCurrentLanguage := FILEY_LANGUAGES[iLanguage].Code;
    Result := True;
  except
    on E: Exception do
    begin
      LogError('ApplyLanguage(' + ACode + ') failed, staying in English', E);
      ResetResourceTables;
      Result := False;
    end;
  end;
  DebugLog('ApplyLanguage: ' + FCurrentLanguage);
end;

function CurrentLanguage: String;
begin
  Result := FCurrentLanguage;
end;

function LanguageNativeName(const ACode: String): String;
var
  i: Integer;
begin
  i := IndexOfLanguage(ACode);
  if i >= 0 then
    Result := FILEY_LANGUAGES[i].NativeName
  else
    Result := ACode;
end;

function IsCjkLanguage(const ACode: String): Boolean;
var
  s: String;
begin
  s := LowerCase(Copy(ACode, 1, 2));
  Result := (s = 'ja') or (s = 'ko') or (s = 'zh');
end;

function IsRightToLeftLanguage(const ACode: String): Boolean;
begin
  Result := SameText(Copy(ACode, 1, 2), 'he');
end;

end.
