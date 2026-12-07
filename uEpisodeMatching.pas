{ Filey - uEpisodeMatching.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uEpisodeMatching

   Everything needed to recognise a season/episode marker (S01E01, 1x01,
   101, ...) inside a video file name, and to pull the show title, episode
   number, and episode name back out of it.

   This unit was extracted from TForm1 (uMain.pas): TEpisodePattern,
   TEpPatterns, TEpisodeMatch, and every TForm1 method whose job was purely
   pattern-matching an episode out of a string (BuildEpisodeNumber,
   ExtractEpisodeName, ExtractTitleFromFilename, FormatEpStr, GetEpNumName,
   InitializeEpisodePatterns and ValidateEpisodeNumber) now live on
   TEpisodeMatcher below. Nothing here touches a TDbf, a grid, or any other
   UI/database state - the owning form is responsible for all of that.

   TForm1 still owns filename sanitisation (FixWinFileName), because that
   routine is a general-purpose helper used well outside of episode
   matching. TEpisodeMatcher calls back into it (or whatever sanitiser the
   owner prefers) through the OnSanitizeFileName event, so this unit stays
   fully self-contained and independently testable.
============================================================================== }

unit uEpisodeMatching;

{$mode objfpc}
{$LONGSTRINGS ON}
{$H+}

interface

uses
  Classes, Generics.Collections, LazFileUtils, LazLogger, LazUTF8, RegExpr,
  StrUtils, SysUtils, uManagedUtils, uUtils;

type
  // Lets the owning form (or a unit test) supply whatever filename
  // sanitisation it wants; TEpisodeMatcher never needs to know how a
  // "clean" filename is produced, only that one can be requested.
  TFileNameSanitizeFunc = function(const AFileName: String): String;

  { TEpisodePattern }
  TEpisodePattern = class
  private
    FRegEx: TSmartRegEx; // Owns and manages the TRegExpr lifetime

  public
    AddSeasonZero, AddEpisodeZero: Boolean;
    // True for patterns with no literal S/E letters to anchor on (the NxN
    // family and the bare \d{3}/\d{4} fallbacks). These are the only ones
    // that can be fooled by a resolution (1920x1080), a codec tag (x264),
    // or a bare release year (2019) - see AdvanceToUnambiguousMatch and
    // IsKnownNonEpisodeToken in TEpisodeMatcher, which guard them.
    NumericGuard: Boolean;
    PatternName: String;
    RegexPattern: String;
    SeasonPos, SeasonLen, EpisodePos, EpisodeLen: Integer;
    constructor Create(const R: String; const SP, SL, EP, EL: Integer;
      const ASZ, AEZ, ANG: Boolean; const n: String);
    function Engine: TRegExpr;
    destructor Destroy; override;
  end;

  //TObjectList calls Free on each element when the list is freed,
  //which triggers TEpisodePattern.Destroy,
  //which calls FRegEx.FreeInstance
  TEpPatterns = class(specialize TObjectList<TEpisodePattern>);

  TEpisodeMatch = record
    EpName: String;
    // Normalised: always SnnEnn (S03E01), whatever the file name said.
    EpNum: String;
    Found: Boolean;
    // The episode marker exactly as it appears in the file name ("3x01",
    // "101", "S1E5", "S01.E01"). What ExtractTitleFromFilename and
    // ExtractEpisodeName must look for: EpNum isn't in a name written any
    // way other than SnnEnn, so searching for it there used to return the
    // whole file name as the show's title, and no episode name.
    Matched: String;
  end;

  // What a file's name says for its row in LIST.DBF (ReadFileName).
  TFileNameParts = record
    // Normalised (SnnEnn); '' when there is none, or it isn't valid.
    EpNum: String;
    // An episode number found but not valid ('' otherwise), to be logged.
    BadEpNum: String;
    // HasEpName False: nothing to say about the episode name, and EPNAME is
    // left as it is. True: EpName is it, even ''.
    EpName: String;
    HasEpName: Boolean;
    // The show's title: what comes before the episode marker, or the whole
    // name made safe when there is none.
    Title: String;
  end;

  { TEpisodeMatcher }
  TEpisodeMatcher = class
  private
    FOnSanitizeFileName: TFileNameSanitizeFunc;
    FPatterns: TEpPatterns;
    // Walks Pattern's current (already-Exec'd) match forward via ExecNext
    // past any occurrence that HasNumericNeighbourConflict or
    // IsKnownNonEpisodeToken rejects as a false positive, stopping at the
    // first clean one. Returns False once the pattern has no occurrences
    // left in AFileName to try. Only ever called for NumericGuard patterns.
    function AdvanceToUnambiguousMatch(Pattern: TEpisodePattern;
      const AFileName: String): Boolean;
    // True if the character immediately before or after the match (at the
    // given 1-based byte position/length, as returned by TRegExpr's
    // MatchPos[0]/MatchLen[0]) is a digit, 'x'/'X', or - trailing side only
    // - 'p'/'P'/'i'/'I'; i.e. the match is sitting directly against another
    // number or a resolution/scan-type suffix (1920x1080, 1080p, 1080i)
    // rather than being a standalone token.
    function HasNumericNeighbourConflict(const AFileName: String;
      MatchStart, MatchLength: Integer): Boolean;
    procedure InitializePatterns;
    // True if Digits (a bare 3- or 4-digit match with no S/E letters) is a
    // known resolution/codec tag (720, 1080, x264...). Years are NOT
    // rejected: "2019" is read as S20E19 - see the implementation for why.
    // Belt-and-braces alongside HasNumericNeighbourConflict
    // for tokens that no longer have a tell-tale neighbour (e.g. a bare
    // "264" left after other cleanup already stripped the "x").
    function IsKnownNonEpisodeToken(const Digits: String): Boolean;
    function SanitizeFileName(const AFileName: String): String;

  public
    constructor Create;
    function BuildEpisodeNumber(const Season, Episode: String;
      AddSeasonZero, AddEpisodeZero: Boolean): String;
    function ExtractEpisodeName(
      const FileName, EpisodeNumber: String): String;
    function ExtractTitleFromFilename(
      const FileName, EpisodeNumber: String): String;
    function FormatEpStr(s: String): String;
    function GetEpNumName(const curFile: String): TEpisodeMatch;
    // The episode number, episode name and title in a file's name. AGiven
    // is the file as it was added, perhaps with its folder; AName its name
    // alone. The episode number is looked for in AGiven, so a folder named
    // for the episode can supply it, and only for an episode file
    // (AEpisodeFile: a video or subtitle file). The episode name and title
    // come from AName; an episode name from AGiven is kept only when AName
    // has no episode marker. One match when AGiven is AName.
    //   ('/tv/Show.S01E02.Pilot.mkv', 'Show.S01E02.Pilot.mkv', True)
    //     -> EpNum 'S01E02', EpName 'Pilot', Title 'Show'
    function ReadFileName(const AGiven, AName: String;
      AEpisodeFile: Boolean): TFileNameParts;
    function ValidateEpisodeNumber(const EpisodeNum: String): Boolean;
    destructor Destroy; override;
    // Assign this to a method (e.g. Form1.FixWinFileName) that turns a raw
    // filename into a safe, comparable string. If left unassigned, a
    // minimal Trim(ExtractFileName(...)) fallback is used instead.
    property OnSanitizeFileName: TFileNameSanitizeFunc
      read FOnSanitizeFileName write FOnSanitizeFileName;
  end;

type
  // Which shows' episode pages to download ahead of a lookup, together,
  // rather than one by one as each show's first file comes up. Made with
  // the title keys still to be looked up; then each SHOWS.DBF row is
  // passed to AddShow, in one pass. A key is matched to a show the way
  // TShowsFilter.Find's exact step matches one: a whole key in SEARCHTHIS
  // first, and only when no show has it whole, anywhere in SEARCHTHIS -
  // so the page fetched ahead is the show the lookup will settle on.
  TEpsPagePlan = class
  private
    FCounts, FWholeCounts: array of Integer;
    FDates, FDirs, FKeys, FWholeDates, FWholeDirs: array of String;
  public
    constructor Create(AKeys: TStrings);
    // One show: its SEARCHTHIS, DIRECTORY and LOOKUPDATE. The first show
    // a key matches (whole, and anywhere) gives its folder and date.
    procedure AddShow(const ASearchThis, ADirectory, ALookUpDate: String);
    // The pages to fetch, as DownLoadEps would ask for them (ABaseURL +
    // folder + '/'), each once: for each key that matched exactly one
    // show (whole, or anywhere when no show had it whole), with a folder, not looked up on AToday. Empty when that comes
    // to fewer than two - one page has nothing to overlap with. The caller
    // frees the list.
    function PagesToFetch(const AToday, ABaseURL: String): TStringList;
  end;

// What to put in the shows filter when no show matched by itself and the
// person has to pick one: words from each of ASources (the title parsed
// from the file name, then the folder name), cut where the release details
// start - an episode or season number (S02E04, 2x04, S02), a resolution
// (1080p) or a year after the first word - and at six words. Most words
// first, down to one: each as "the institute", which a show's title
// contains, and (two or more words) as "theinstitute", which its
// epguides directory does; then the same without a leading "the", "a",
// "an". A lone word under three letters, or one of those (or "and", "of"),
// is left out: it matches half the list. No duplicates, whatever the
// case; ASources' order is kept.
//   ['The Institute', 'THE.INSTITUTE.S02E04.TRUTH.1080p.WEB-DL']
//     -> ['The Institute', 'TheInstitute', 'Institute']
function ShowSearchCandidates(const ASources: array of String): TStringArray;

// The first year (1900-2099) in AName, which must be a valid file name,
// with the text before it (ATitle) and between it and the next year, or
// the end (AEpName). False, with all three '', if there is no year.
//   'Partners (2012).S01E01.Pilot' -> '2012', 'Partners (', ').S01E01.Pilot'
function SplitAtYear(const AName: String;
  out AYear, ATitle, AEpName: String): Boolean;

// A show title with its year, as LIST.DBF's TITLE keeps it: the year joined
// on with '_' (after a '.' or '(' before it), other '.'s dropped, '(' made
// '_', and anything but letters, digits, '-' and '_' left out.
//   'Partners (2012' -> 'Partners_2012'
function NormalizeTitleAndYear(const s: String): String;

implementation

uses
  Character;

{$REGION 'TEpisodePattern'}
constructor TEpisodePattern.Create(const R: String;
  const SP, SL, EP, EL: Integer; const ASZ, AEZ, ANG: Boolean;
  const n: String);
begin
  RegexPattern := R;
  SeasonPos := SP;
  SeasonLen := SL;
  EpisodePos := EP;
  EpisodeLen := EL;
  AddSeasonZero := ASZ;
  AddEpisodeZero := AEZ;
  NumericGuard := ANG;
  PatternName := n;
  FRegEx.Value.Expression := R;
  FRegEx.Value.Compile;
end;

function TEpisodePattern.Engine: TRegExpr;
begin
  Result := FRegEx.Value;
end;

destructor TEpisodePattern.Destroy;
begin
  FRegEx.FreeInstance;   // explicit, deterministic, sequenced correctly
  inherited Destroy;
end;
{$ENDREGION}

{$REGION 'TEpisodeMatcher'}
constructor TEpisodeMatcher.Create;
begin
  inherited Create;
  FPatterns := TEpPatterns.Create;
  FPatterns.Capacity := 17; // Pre-allocates the memory in one shot
  InitializePatterns;
end;

function TEpisodeMatcher.AdvanceToUnambiguousMatch(Pattern: TEpisodePattern;
  const AFileName: String): Boolean;
begin
  // Only ever called right after Pattern.Engine.Exec(AFileName) succeeded,
  // so there's always a current match to test first.
  Result := True;
  while HasNumericNeighbourConflict(AFileName, Pattern.Engine.MatchPos[0],
      Pattern.Engine.MatchLen[0]) or IsKnownNonEpisodeToken(
      Pattern.Engine.Match[0]) do
  begin
    if not Pattern.Engine.ExecNext then Exit(False);
  end;
end;

function TEpisodeMatcher.BuildEpisodeNumber(const Season, Episode: String;
  AddSeasonZero, AddEpisodeZero: Boolean): String;
var
  SeasonFormatted: String = '';
  EpisodeFormatted: String = '';
begin
  Result := '';
  try
    // Format season part
    if AddSeasonZero and (Length(Season) = 1) then
      SeasonFormatted := sb(['0', Season])
    else
      SeasonFormatted := Season;
    // Format episode part
    if AddEpisodeZero and (Length(Episode) = 1) then
      EpisodeFormatted := sb(['0', Episode])
    else
      EpisodeFormatted := Episode;
    // Build final result
    Result :=
      sb(['S', SeasonFormatted, 'E', EpisodeFormatted]);
  except
    on E: Exception do
    begin
      LogError(sb(['Error building episode number for Season=',
        Season, ', Episode=', Episode]), E);
      Result := '';
    end;
  end;
end;

function TEpisodeMatcher.ExtractEpisodeName(
  const FileName, EpisodeNumber: String): String;
var
  CleanFileName: String;
  EpisodePos: Integer;
  NamePart: String;
  p: PChar;
begin
  Result := '';
  if (FileName = '') or (EpisodeNumber = '') then Exit;
  try
    // Step 1: Clean and isolate filename
    CleanFileName := SanitizeFileName(ExtractFileNameOnly(
      SafeExpandFilename(FileName)));
    // Step 2: Search case-insensitively (soMatchCase omitted), so that
    // any capitalisation of the episode code (S01E01 / s01e01) is found.
    // soDown: without it SearchBuf searches BACKWARDS from SelStart - here
    // the very start - so it never found anything, and this always
    // returned ''.
    p := SearchBuf(PChar(CleanFileName), Length(CleanFileName),
      0, 0, EpisodeNumber, [soDown]);
    if p <> nil then
    begin
      EpisodePos := p - PChar(CleanFileName) + 1;
      // Step 3: Extract everything after the episode number
      NamePart := Copy(CleanFileName, EpisodePos +
        Length(EpisodeNumber), MaxInt);
      // Step 4: Remove leading separators ('.', '-', '_', ' ')
      // TrimLeftSet is very fast and cleaner than a while loop
      NamePart := TrimLeftSet(NamePart, ['.', '-', '_', ' ']);
      // No extension to remove: ExtractFileNameOnly took it off above.
      Result := Trim(NamePart);
    end;
  except
    on E: Exception do
    begin
      LogError(sb(['Error extracting episode name from: ',
        Copy(FileName, 1, 50)]), E);
      Result := '';
    end;
  end;
end;

function TEpisodeMatcher.ExtractTitleFromFilename(
  const FileName, EpisodeNumber: String): String;
var
  CleanFileName: String = '';
  EpisodePos: Integer = 0;
  TitlePart: String = '';
begin
  Result := 'Unknown_Series';
  if Length(FileName) = 0 then Exit;
  if Length(EpisodeNumber) = 0 then
  begin
    // Fallback to cleaned filename if no episode number
    Result := SanitizeFileName(ExtractFileNameOnly(FileName));
    if Length(Result) = 0 then Result := 'Unknown_Series';
    Exit;
  end;
  try
    // Clean filename using actual Lazarus functions, then the sanitizer
    CleanFileName := ExtractFileName(SafeExpandFilename(FileName));
    CleanFileName := SanitizeFileName(ExtractFileNameOnly(CleanFileName));
    // Find position of episode number in filename
    EpisodePos := PosInsensitive(EpisodeNumber, CleanFileName);
    if EpisodePos > 1 then
    begin
      // Extract everything before the episode number.
      // EpisodePos is a CHARACTER position (from PosInsensitive, which is
      // UTF8-based) so the cut must be UTF8Copy - a plain Copy here would
      // use EpisodePos-1 as a BYTE count and truncate short on any title
      // with multi-byte characters before the episode marker.
      TitlePart := UTF8Copy(CleanFileName, 1, EpisodePos - 1);
      // Clean up the title part
      TitlePart := Trim(TitlePart);
      // Remove common separators from end
      while (Length(TitlePart) > 0) and
        (TitlePart[Length(TitlePart)] in ['.', '-', '_', ' ']) do
        Delete(TitlePart, Length(TitlePart), 1);
      Result := Trim(TitlePart);
    end
    else
    begin
      // If episode number not found or at beginning, use whole filename
      Result := CleanFileName;
    end;
    // Ensure we have something
    if Length(Result) = 0 then Result := 'Unknown_Series';
  except
    on E: Exception do
    begin
      LogError(sb(['Error extracting title from: ',
        Copy(FileName, 1, 50)]), E);
      Result := 'Error_Series';
    end;
  end;
end;

function TEpisodeMatcher.FormatEpStr(s: String): String;
const
  Delims: TSysCharSet = ['-', 'x', 'X', 'e', 'E'];
var
  SeasonNumber, EpisodeNumber: Integer;
begin
  Result := '';
  if s.IsEmpty then Exit;
  // 'S' is deliberately NOT in Delims - adding it there would make a
  // LEADING delimiter split field 1 as empty, breaking plain "1x01" input.
  // Instead, strip a leading S/s once, up front, so this function's own
  // output ("S01E01") is accepted back as input without the season field
  // failing to parse.
  if (s <> '') and (UpCase(s[1]) = 'S') then Delete(s, 1, 1);
  if not TryStrToInt(ExtractDelimited(1, s, Delims), SeasonNumber) then
  begin
    LogError(sb(['FormatEpStr: could not parse season from: ', s]));
    Exit;
  end;
  if not TryStrToInt(ExtractDelimited(2, s, Delims), EpisodeNumber) then
  begin
    LogError(sb(['FormatEpStr: could not parse episode from: ', s]));
    Exit;
  end;
  Result := 'S' + Format('%.*d', [2, SeasonNumber]) + 'E' +
    Format('%.*d', [2, EpisodeNumber]);
end;

function TEpisodeMatcher.GetEpNumName(const curFile: String): TEpisodeMatch;
var
  EpisodePart, EpNameCandidate, MatchedText, SeasonPart: String;
  Pattern: TEpisodePattern;
begin
  Result := Default(TEpisodeMatch); // Zeros out strings, booleans, and objects
  if curFile.IsEmpty then Exit;
  for Pattern in FPatterns do
  begin
    // HUGE SPEED BOOST: No compilation happens here anymore.
    // We just reuse the engine that was built at startup!
    if not Pattern.Engine.Exec(curFile) then Continue;
    // Bare numeric patterns (NxN and the \d{3}/\d{4} fallbacks) have no S/E
    // letters to anchor on, so their first match in the file might be a
    // resolution, codec tag, or year rather than a real episode marker.
    // Walk forward to the first clean occurrence, or give up on this
    // pattern entirely if none exists. Patterns with real S/E letters
    // can't be confused this way, so they skip this check completely.
    if Pattern.NumericGuard and not
      AdvanceToUnambiguousMatch(Pattern, curFile) then Continue;
    // TRegExpr stores the match results inside the engine instance itself
    MatchedText := Pattern.Engine.Match[0];
    if MatchedText.IsEmpty then Continue;
    SeasonPart := SafeCopy(MatchedText, Pattern.SeasonPos, Pattern.SeasonLen);
    EpisodePart := SafeCopy(MatchedText, Pattern.EpisodePos,
      Pattern.EpisodeLen);
    if SeasonPart.IsEmpty or EpisodePart.IsEmpty then Continue;
    Result.EpNum := BuildEpisodeNumber(SeasonPart, EpisodePart,
      Pattern.AddSeasonZero, Pattern.AddEpisodeZero);
    if Result.EpNum.IsEmpty then Continue;
    // --- SUCCESS PATH ---
    // Fixed issue with out-of-order resolution/codec occurring before
    // Season/Episode info.  Now uses Copy, rather than RegEx split.
    EpNameCandidate := Copy(curFile, Pattern.Engine.MatchPos[0] +
      Pattern.Engine.MatchLen[0], MaxInt);
    if EpNameCandidate.IsNotEmpty then Result.EpName := EpNameCandidate;
    Result.Matched := MatchedText;
    Result.Found := True;
    Break;
  end;
  if IsDebugBuild and not Result.Found then
    DebugLog(sb(['No episode pattern found in file: ', Copy(curFile, 1, 100)]));
end;

function TEpisodeMatcher.HasNumericNeighbourConflict(const AFileName: String;
  MatchStart, MatchLength: Integer): Boolean;
const
  BeforeSet: TSysCharSet = ['0'..'9', 'x', 'X'];
  AfterSet: TSysCharSet = ['0'..'9', 'x', 'X', 'p', 'P', 'i', 'I'];
begin
  // MatchStart/MatchLength come straight from TRegExpr's MatchPos[0] /
  // MatchLen[0], which - like AFileName itself - are byte offsets into the
  // (UTF-8) AnsiString, not UTF8 character offsets (see TRegExpr's own
  // RegExprString = AnsiString definition). Plain byte indexing below is
  // still safe on a filename holding multi-byte characters: every char
  // tested for here is plain ASCII, and a UTF-8 continuation byte (always
  // >= $80) can never equal any of them, so it always, correctly, reads as
  // "not a conflicting neighbour".
  Result :=
    ((MatchStart > 1) and (AFileName[MatchStart - 1] in BeforeSet)) or
    ((MatchStart + MatchLength <= Length(AFileName)) and
    (AFileName[MatchStart + MatchLength] in AfterSet));
end;

//jcf:format=off
procedure TEpisodeMatcher.InitializePatterns;
const F = False; T = True;
begin
  FPatterns.Clear;
  // Regex Pattern                SP SL EP EL ASZ AEZ  NG  Pattern Name
  //
  // --- explicit S..E.. markers: unambiguous (NG always False) ---
  // Each 3-digit-episode pattern is listed *before* its 2-digit sibling in
  // the same season-width group. \d{2} right after E is perfectly happy
  // matching just the first two digits of a 3-digit episode number
  // (S01E100 -> match "S01E10", dropping the trailing "0"), so whichever
  // pattern is tried first wins, and the longer one has to go first.
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{2}[Ee]\d{3}',   2, 2, 5, 3, F, F, F, 'S01E100'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{2}\.[Ee]\d{3}', 2, 2, 6, 3, F, F, F, 'S01.E100'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{2}[Ee]\d{2}',   2, 2, 5, 2, F, F, F, 'S01E01'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{2}\.[Ee]\d{2}', 2, 2, 6, 2, F, F, F, 'S01.E01'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{2}[Ee]\d{1}',   2, 2, 5, 1, F, T, F, 'S01E1'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{2}\.[Ee]\d{1}', 2, 2, 6, 1, F, T, F, 'S01.E1'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{1}[Ee]\d{3}',   2, 1, 4, 3, T, F, F, 'S1E100'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{1}\.[Ee]\d{3}', 2, 1, 5, 3, T, F, F, 'S1.E100'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{1}[Ee]\d{2}',   2, 1, 4, 2, T, F, F, 'S1E01'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{1}\.[Ee]\d{2}', 2, 1, 5, 2, T, F, F, 'S1.E01'));
  FPatterns.Add(TEpisodePattern.Create('[Ss]\d{1}[Ee]\d{1}',   2, 1, 4, 1, T, T, F, 'S1E1'));
  // --- NxN and bare-digit fallbacks: no S/E letters at all, so these are
  // the ones a resolution (1920x1080), a codec tag (x264/x265), or a bare
  // year (2019) can be mistaken for. NG=True routes them through
  // AdvanceToUnambiguousMatch / IsKnownNonEpisodeToken in GetEpNumName
  // instead of regex lookaround: the RegExpr unit as shipped with stock
  // FPC/Lazarus does not implement (?=..)/(?!..)/(?<=..)/(?<!..) at all -
  // confirmed against FPC 3.2.2's bundled regexpr.pas, where every one of
  // those raises "TRegExpr compile: unrecognized modifier" at runtime. The
  // updated Sorokin/Torgashin engine that does support them isn't what FPC
  // packages by default (see fpc-pascal list, "TRegExpr in FPC 3.2.4 is
  // still old", Jan 2025) - so this stays plain, portable regex plus a
  // small amount of Pascal either side of Exec/ExecNext.
  FPatterns.Add(TEpisodePattern.Create('\d{2}[Xx]\d{2}',       1, 2, 4, 2, F, F, T, '01x01'));
  FPatterns.Add(TEpisodePattern.Create('\d{1}[Xx]\d{2}',       1, 1, 3, 2, T, F, T, '1x01'));
  FPatterns.Add(TEpisodePattern.Create('\d{2}[Xx]\d{1}',       1, 2, 4, 1, F, T, T, '01x1'));
  FPatterns.Add(TEpisodePattern.Create('\d{1}[Xx]\d{1}',       1, 1, 3, 1, T, T, T, '1x1'));
  FPatterns.Add(TEpisodePattern.Create('\d{4}',                1, 2, 3, 2, F, F, T, '1001'));
  FPatterns.Add(TEpisodePattern.Create('\d{3}',                1, 1, 2, 2, T, F, T, '101'));
end;

function TEpisodeMatcher.IsKnownNonEpisodeToken(const Digits: String): Boolean;
const
  // 3-digit resolution/codec tags. Mostly belt-and-braces on top of
  // HasNumericNeighbourConflict, for a bare token that lost its tell-tale
  // neighbour to earlier cleanup (e.g. a lone "264" with the "x" gone).
  ExcludedTriples: array[0..3] of String = ('720', '480', '264', '265');
  // 4-digit resolution tags, same reasoning. Deliberately no 19xx/20xx
  // "looks like a year" check here - a bare 4-digit fallback match is
  // allowed to stand as SxxExx even for season 19/20, since a false
  // negative on a genuine year is judged the lesser cost for this
  // collection than mis-parsing a real season-19+ dailies show.
  ExcludedQuads: array[0..1] of String = ('1080', '2160');
var
  i: Integer;
begin
  Result := False;
  case Length(Digits) of
    3:
      for i := Low(ExcludedTriples) to High(ExcludedTriples) do
        if Digits = ExcludedTriples[i] then Exit(True);
    4:
      for i := Low(ExcludedQuads) to High(ExcludedQuads) do
        if Digits = ExcludedQuads[i] then Exit(True);
  end;
end;

function TEpisodeMatcher.SanitizeFileName(const AFileName: String): String;
begin
  if Assigned(FOnSanitizeFileName) then
    Result := FOnSanitizeFileName(AFileName)
  else
    Result := Trim(ExtractFileName(AFileName));
  if Result.IsEmpty then Result := 'unnamed_file';
end;

function TEpisodeMatcher.ReadFileName(const AGiven, AName: String;
  AEpisodeFile: Boolean): TFileNameParts;
var
  Given, Named: TEpisodeMatch;
  sEpName: String;
begin
  Result := Default(TFileNameParts);
  Given := Default(TEpisodeMatch);
  if AEpisodeFile and (AGiven <> '') then
  begin
    Given := GetEpNumName(AGiven);
    if Given.EpNum <> '' then
      if ValidateEpisodeNumber(Given.EpNum) then
      begin
        Result.EpNum := Given.EpNum;
        // Given.Matched: the marker as the file writes it (TEpisodeMatch).
        sEpName := ExtractEpisodeName(AGiven, Given.Matched);
        if sEpName <> '' then
        begin
          Result.EpName := sEpName;
          Result.HasEpName := True;
        end;
      end
      else
        Result.BadEpNum := Given.EpNum;
  end;
  if (AName = '') or (ExtractFileNameOnly(AName) = '') then Exit;
  if AEpisodeFile and (AName = AGiven) then Named := Given
  else
    Named := GetEpNumName(AName);
  if not Named.Found then
  begin
    Result.Title := FixWinFileName(ExtractFileNameOnly(AName));
    Exit;
  end;
  Result.EpName := ExtractEpisodeName(AName, Named.Matched);
  Result.HasEpName := True;
  Result.Title := ExtractTitleFromFilename(AName, Named.Matched);
end;

function TEpisodeMatcher.ValidateEpisodeNumber(
  const EpisodeNum: String): Boolean;
var
  L: Integer;
begin
  Result := False;
  L := Length(EpisodeNum);
  // Minimum possible length is 4: "S1E1"
  if L < 4 then Exit;
  // Must start with 'S'
  if (EpisodeNum[1] <> 'S') and (EpisodeNum[1] <> 's') then Exit;
  // The logic: Find the 'E', ensure digits exist between S and E, and after E.
  // This mimics your '^S\d{1,2}E\d{1,2}' pattern exactly.
  // Check S digits (position 2 and maybe 3)
  if not (EpisodeNum[2] in ['0'..'9']) then Exit;
  if EpisodeNum[3] in ['0'..'9'] then
  begin
    if L < 5 then Exit; //prevent Range check error
    // Format is SxxE...
    if UpCase(EpisodeNum[4]) <> 'E' then Exit;
    // Check E digits
    if not (EpisodeNum[5] in ['0'..'9']) then Exit;
  end
  else
  begin
    // Format is SxE...
    if UpCase(EpisodeNum[3]) <> 'E' then Exit;
    // Check E digits
    if not (EpisodeNum[4] in ['0'..'9']) then Exit;
  end;
  Result := True;
end;

destructor TEpisodeMatcher.Destroy;
begin
  FreeAndNil(FPatterns);
  //TObjectList frees each TEpisodePattern, which frees its FRegEx
  inherited Destroy;
end;
//jcf:format=on

{$ENDREGION}

constructor TEpsPagePlan.Create(AKeys: TStrings);
var
  i: Integer;
begin
  inherited Create;
  SetLength(FKeys, AKeys.Count);
  for i := 0 to AKeys.Count - 1 do FKeys[i] := AKeys[i];
  SetLength(FCounts, Length(FKeys));
  SetLength(FDirs, Length(FKeys));
  SetLength(FDates, Length(FKeys));
  SetLength(FWholeCounts, Length(FKeys));
  SetLength(FWholeDirs, Length(FKeys));
  SetLength(FWholeDates, Length(FKeys));
end;

procedure TEpsPagePlan.AddShow(const ASearchThis, ADirectory,
  ALookUpDate: String);
var
  k: Integer;
begin
  for k := 0 to High(FKeys) do
    if UTF8ContainsText(ASearchThis, FKeys[k]) then
    begin
      Inc(FCounts[k]);
      if FCounts[k] = 1 then
      begin
        FDirs[k] := Trim(ADirectory);
        FDates[k] := Trim(ALookUpDate);
      end;
      // A key never holds '|': this is one of SEARCHTHIS's keys, whole.
      if UTF8ContainsText(ASearchThis, '|' + FKeys[k] + '|') then
      begin
        Inc(FWholeCounts[k]);
        if FWholeCounts[k] = 1 then
        begin
          FWholeDirs[k] := Trim(ADirectory);
          FWholeDates[k] := Trim(ALookUpDate);
        end;
      end;
    end;
end;

function TEpsPagePlan.PagesToFetch(const AToday, ABaseURL: String): TStringList;
var
  i: Integer;
  sDate, sDir, sURL: String;
begin
  Result := TStringList.Create;
  Result.CaseSensitive := True;
  for i := 0 to High(FKeys) do
  begin
    if FWholeCounts[i] = 1 then
    begin
      sDir := FWholeDirs[i];
      sDate := FWholeDates[i];
    end
    else if (FWholeCounts[i] = 0) and (FCounts[i] = 1) then
    begin
      sDir := FDirs[i];
      sDate := FDates[i];
    end
    else
      Continue;
    if (sDir <> '') and (sDate <> AToday) then
    begin
      sURL := ABaseURL + sDir + '/';
      if Result.IndexOf(sURL) < 0 then Result.Add(sURL);
    end;
  end;
  if Result.Count < 2 then Result.Clear;
end;

function ShowSearchCandidates(const ASources: array of String): TStringArray;
const
  cMaxWords = 6;
var
  Words: TStringArray;
  Seen: TStringList;
  RE: TRegExpr;
  sSource, sWord, sClean: String;
  i: Integer;

  procedure AddCandidate(const ACandidate: String);
  begin
    if (ACandidate = '') or (Seen.IndexOf(UTF8LowerCase(ACandidate)) >= 0) then
      Exit;
    Seen.Add(UTF8LowerCase(ACandidate));
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := ACandidate;
  end;

  function IsFillerWord(const AWord: String): Boolean;
  begin
    Result := AnsiMatchText(AWord, ['the', 'and', 'of', 'a', 'an']);
  end;

  // Words[AFirst..ALast] joined by ASep.
  function Joined(AFirst, ALast: Integer; const ASep: String): String;
  var
    k: Integer;
  begin
    Result := Words[AFirst];
    for k := AFirst + 1 to ALast do Result := Result + ASep + Words[k];
  end;

  // Words[AFirst..] and then fewer of them, as described above.
  procedure AddFrom(AFirst: Integer);
  var
    iLast: Integer;
  begin
    for iLast := High(Words) downto AFirst do
      if iLast > AFirst then
      begin
        AddCandidate(Joined(AFirst, iLast, ' '));
        AddCandidate(Joined(AFirst, iLast, ''));
      end
      else if (Length(Words[AFirst]) >= 3) and
        not IsFillerWord(Words[AFirst]) then
        AddCandidate(Words[AFirst]);
  end;

begin
  Result := nil;
  Seen := TStringList.Create;
  RE := TRegExpr.Create;
  try
    RE.ModifierI := True;
    for sSource in ASources do
    begin
      // Every ASCII character that isn't a letter or digit separates words
      // (dots, dashes, underscores, brackets); UTF-8 letters are kept whole.
      sClean := sSource;
      for i := 1 to Length(sClean) do
        if (Ord(sClean[i]) < 128) and
          not (sClean[i] in ['0'..'9', 'A'..'Z', 'a'..'z']) then
          sClean[i] := ' ';
      Words := nil;
      for sWord in sClean.Split([' '], TStringSplitOptions.ExcludeEmpty) do
      begin
        RE.Expression := '^(S\d{1,2}(E\d{1,3})?|E\d{1,3}|\d{1,2}x\d{1,3}|\d{3,4}[pi])$';
        if RE.Exec(sWord) then Break;
        RE.Expression := '^(19|20)\d\d$';
        if (Length(Words) > 0) and RE.Exec(sWord) then Break;
        SetLength(Words, Length(Words) + 1);
        Words[High(Words)] := sWord;
        if Length(Words) = cMaxWords then Break;
      end;
      if Length(Words) = 0 then Continue;
      AddFrom(0);
      // "The Institute" also as "Institute": the article alone is useless,
      // and some shows are listed without it.
      if IsFillerWord(Words[0]) and (Length(Words) > 1) then AddFrom(1);
    end;
  finally
    RE.Free;
    Seen.Free;
  end;
end;

function SplitAtYear(const AName: String;
  out AYear, ATitle, AEpName: String): Boolean;
var
  sCleanName: String;
  Pieces: TSmartStrings;
  YearRegEx: TSmartRegEx;
begin
  AYear := '';
  ATitle := '';
  AEpName := '';
  sCleanName := efn(AName);
  if sCleanName.IsBlank then Exit(False);
  if not HasValidFileNameChars(sCleanName, False) then Exit(False);
  YearRegEx.Value.Expression := '(19|20)\d{2}'; // 1900-2099
  if not YearRegEx.Value.Exec(AName) then Exit(False);
  AYear := YearRegEx.Value.Match[0];
  YearRegEx.Value.Split(AName, Pieces.Value);
  if Pieces.Value.Count > 0 then ATitle := Pieces.Value.Strings[0];
  if Pieces.Value.Count > 1 then AEpName := Pieces.Value.Strings[1];
  Result := True;
end;

function NormalizeTitleAndYear(const s: String): String;
  // Single forward pass instead of six full ReplaceStr passes followed by a
  // separate filter pass. The year-prefix patterns ('.20'/'.19'/'(20'/'(19')
  // are checked first at each position - same precedence the six sequential
  // calls had, since each earlier pass ran before the general '.'/'(' passes
  // that would otherwise have already consumed those characters.
const
  // Read-only - never reassigned - so this belongs in const, not as a
  // var-with-initializer (which FPC treats as one-time-initialized static
  // storage rather than a per-call reset; harmless here since nothing ever
  // writes to it, but const says so honestly instead of by accident).
  GoodChars: set of char = ['0'..'9', 'A'..'Z', 'a'..'z', '-', '_'];
var
  i: Integer = 1;
  Len: Integer = 0;
  ULen: Integer = 0;
  CP: cardinal = 0;
begin
  Result := '';
  if s = '' then Exit;
  Len := Length(s);
  while i <= Len do
  begin
    case s[i] of
      '.':
        if (i + 2 <= Len) and (s[i + 1] = '2') and (s[i + 2] = '0') then
        begin
          sb(Result, '_'); sb(Result, '2'); sb(Result, '0');
          Inc(i, 3);
        end
        else if (i + 2 <= Len) and (s[i + 1] = '1') and (s[i + 2] = '9') then
        begin
          sb(Result, '_'); sb(Result, '1'); sb(Result, '9');
          Inc(i, 3);
        end
        else
          Inc(i); // lone '.' - dropped, matching the original '.' -> '' pass
      '(':
        if (i + 2 <= Len) and (s[i + 1] = '2') and (s[i + 2] = '0') then
        begin
          sb(Result, '_'); sb(Result, '2'); sb(Result, '0');
          Inc(i, 3);
        end
        else if (i + 2 <= Len) and (s[i + 1] = '1') and (s[i + 2] = '9') then
        begin
          sb(Result, '_'); sb(Result, '1'); sb(Result, '9');
          Inc(i, 3);
        end
        else
        begin
          sb(Result, '_');
          Inc(i);
        end;
      else
      begin
        // Byte-only here would test each byte of a multi-byte character
        // against an ASCII-only set and drop all of them - silently
        // destroying accented/non-Latin letters in the title instead of
        // keeping them. Decode the codepoint for anything non-ASCII.
        ULen := UTF8CodepointSize(@s[i]);
        if ULen = 1 then
        begin
          if s[i] in GoodChars then sb(Result, s[i]);
        end
        else
        begin
          CP := UTF8CodepointToUnicode(@s[i], ULen);
          if (CP <= $FFFF) and TCharacter.IsLetterOrDigit(widechar(CP)) then
            sb(Result, Copy(s, i, ULen));
        end;
        Inc(i, ULen);
      end;
    end;
  end;
end;

initialization
  DebugLog('uEpisodeMatching.pas initialization');

end.
