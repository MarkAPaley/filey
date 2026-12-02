unit tcTranslations;

{ Every languages/filey.<code>.po translates every text in filey.pot, with
  none left fuzzy or with the wrong placeholders - which the LCL would
  silently show in English instead. Reads ../languages, so run the tests
  from src/tests. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, Translations, uBaseUtils;

type
  TTranslationTests = class(TTestCase)
  published
    procedure EveryLanguageIsComplete;
  end;

implementation

const
  CODES: array[0..10] of String =
    ('de', 'es', 'fr', 'it', 'ja', 'ko', 'nl', 'pl', 'pt_BR', 'ru', 'zh_CN');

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

initialization
  RegisterTest(TTranslationTests);

end.
