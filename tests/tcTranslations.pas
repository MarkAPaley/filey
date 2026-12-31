{ Filey - tcTranslations.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcTranslations;

{ Every languages/filey.<code>.po translates every text in filey.pot, with
  none left fuzzy or with the wrong placeholders - which the LCL would
  silently show in English instead; and every language has its
  translation of the privacy policy. Reads ../languages and ../, so run the
  tests from src/tests. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StrUtils, fpcunit, testregistry, Translations,
  uBaseUtils, uLanguage, uReadmeTab;

type
  TTranslationTests = class(TTestCase)
  published
    procedure EveryLanguageIsComplete;
    procedure EveryLanguageHasAPrivacyPolicy;
    procedure EveryMenuLanguageIsChecked;
    procedure OnlyHebrewIsRightToLeft;
  end;

implementation

const
  CODES: array[0..11] of String =
    ('de', 'es', 'fr', 'he', 'it', 'ja', 'ko', 'nl', 'pl', 'pt_BR', 'ru',
    'zh_CN');

procedure TTranslationTests.EveryLanguageIsComplete;
var
  Pot, Po: TPOFile;
  Code, LANGUAGES_DIR, sProblems: String;
  i: Integer;
  Item, Tr: TPOFileItem;
begin
  // From the folder the tests were started in: uBaseUtils makes the
  // config folder the current one before any test runs.
  LANGUAGES_DIR := ExpandFileName(IncludeTrailingPathDelimiter(LaunchDir) +
    '..' + PathDelim + 'languages') + PathDelim;
  if not FileExists(LANGUAGES_DIR + 'filey.pot') then
    Fail('no ' + LANGUAGES_DIR + 'filey.pot - run the tests from src/tests');
  sProblems := '';
  Pot := TPOFile.Create(LANGUAGES_DIR + 'filey.pot', True);
  try
    for Code in CODES do
    begin
      Po := TPOFile.Create(LANGUAGES_DIR + 'filey.' + Code + '.po', True);
      try
        for i := 0 to Pot.Count - 1 do
        begin
          Item := Pot.PoItems[i];
          if Item.Original = '' then Continue; // the header
          Tr := Po.FindPoItem(Item.IdentifierLow);
          if (Tr = nil) or (Tr.Translation = '') then
            sProblems := sProblems + LineEnding + Code + ': untranslated ' +
              Item.IdentifierLow
          else if Tr.Original <> Item.Original then
            sProblems := sProblems + LineEnding + Code + ': out of date ' +
              Item.IdentifierLow
          else if Pos('fuzzy', Tr.Flags) > 0 then
            sProblems := sProblems + LineEnding + Code + ': fuzzy ' +
              Item.IdentifierLow
          else if Pos('badformat', Tr.Flags) > 0 then
            sProblems := sProblems + LineEnding + Code +
              ': placeholders differ ' + Item.IdentifierLow;
        end;
      finally
        Po.Free;
      end;
    end;
  finally
    Pot.Free;
  end;
  AssertEquals('translation problems:' + sProblems, '', sProblems);
end;

// Each language's Privacy_Policy.<code>.html (uReadmeTab.LocalizedDocName)
// is in src, with the same sections as the English one. Without it, that
// language's Privacy tab quietly shows the English policy. (Zip Sources
// takes these files from cSourceFiles in zipsources.inc: add a new one
// there too.)
procedure TTranslationTests.EveryLanguageHasAPrivacyPolicy;

  function CountOf(const ANeedle, AText: String): Integer;
  var
    iPos: Integer;
  begin
    Result := 0;
    iPos := Pos(ANeedle, AText);
    while iPos > 0 do
    begin
      Inc(Result);
      iPos := PosEx(ANeedle, AText, iPos + Length(ANeedle));
    end;
  end;

var
  Code, sEnglish, sFile, sProblems, sSrcDir, sText: String;
  Lines: TStringList;
begin
  sSrcDir := ExpandFileName(IncludeTrailingPathDelimiter(LaunchDir) + '..') +
    PathDelim;
  if not FileExists(sSrcDir + 'Privacy_Policy.html') then
    Fail('no ' + sSrcDir + 'Privacy_Policy.html - run the tests from src/tests');
  sProblems := '';
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(sSrcDir + 'Privacy_Policy.html');
    sEnglish := Lines.Text;
    for Code in CODES do
    begin
      sFile := LocalizedDocName('Privacy_Policy.html', Code);
      if not FileExists(sSrcDir + sFile) then
      begin
        sProblems := sProblems + LineEnding + 'missing ' + sFile;
        Continue;
      end;
      Lines.LoadFromFile(sSrcDir + sFile);
      sText := Lines.Text;
      // A translation that fell behind usually lost or gained a part.
      if (CountOf('<h2>', sText) <> CountOf('<h2>', sEnglish)) or
        (CountOf('<li>', sText) <> CountOf('<li>', sEnglish)) or
        (CountOf('<p>', sText) <> CountOf('<p>', sEnglish)) then
        sProblems := sProblems + LineEnding + sFile +
          ': not the same sections as Privacy_Policy.html';
    end;
  finally
    Lines.Free;
  end;
  if sProblems <> '' then Fail(sProblems);
end;

// Each language on the Language menu (FILEY_LANGUAGES) other than English
// is in CODES, so the two tests above check it too.
procedure TTranslationTests.EveryMenuLanguageIsChecked;
var
  Code: String;
  i: Integer;
  bFound: Boolean;
begin
  for i := Low(FILEY_LANGUAGES) to High(FILEY_LANGUAGES) do
  begin
    if FILEY_LANGUAGES[i].Code = 'en' then Continue;
    bFound := False;
    for Code in CODES do
      if Code = FILEY_LANGUAGES[i].Code then bFound := True;
    AssertTrue(FILEY_LANGUAGES[i].Code + ' is not in CODES', bFound);
  end;
  AssertEquals('CODES and FILEY_LANGUAGES (less English)',
    Length(FILEY_LANGUAGES) - 1, Length(CODES));
end;

// Hebrew (and a regional he_IL) lays the window out right to left
// (TForm1.ApplyTextDirection); every other language left to right.
procedure TTranslationTests.OnlyHebrewIsRightToLeft;
var
  i: Integer;
begin
  AssertTrue('he', IsRightToLeftLanguage('he'));
  AssertTrue('he_IL', IsRightToLeftLanguage('he_IL'));
  for i := Low(FILEY_LANGUAGES) to High(FILEY_LANGUAGES) do
    if FILEY_LANGUAGES[i].Code <> 'he' then
      AssertFalse(FILEY_LANGUAGES[i].Code,
        IsRightToLeftLanguage(FILEY_LANGUAGES[i].Code));
  AssertFalse('empty', IsRightToLeftLanguage(''));
end;

initialization
  RegisterTest(TTranslationTests);

end.
