{ Filey - tcEpisodeMatching.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcEpisodeMatching;

{ Episode-number parsing (uEpisodeMatching): which marker is found in a
  file name, how it is normalised, and the show title in front of it. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uEpisodeMatching;

type
  TEpisodeMatchingTests = class(TTestCase)
  private
    FMatcher: TEpisodeMatcher;
    procedure Check(const AFile, AEpNum, AMatched, ATitle: String);
    procedure CheckNotFound(const AFile: String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure SnnEnnForms;
    procedure OtherMarkerForms;
    procedure TitleBeforeNonStandardMarker;
    procedure ResolutionsAndCodecsAreNotEpisodes;
    procedure NoMarker;
    procedure YearReadAsEpisode;
    procedure EpisodeNameAfterMarker;
    procedure BuildEpisodeNumber;
    procedure FormatEpStr;
    procedure ValidateEpisodeNumber;
  end;

  // ReadFileName: what a file's name gives its LIST.DBF row.
  TReadFileNameTests = class(TTestCase)
  private
    FMatcher: TEpisodeMatcher;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure NameGivesAll;
    procedure FolderGivesEpisodeNumber;
    procedure FolderDigitsAreNotEpisodes;
    procedure NotesAreLeftOut;
    procedure NameBeforeFolder;
    procedure OtherFilesGiveNoEpisodeNumber;
    procedure NoMarkerGivesTitleOnly;
    procedure BlankEpisodeNameStillSet;
    procedure NothingGivenNothingRead;
  end;

  // FindAirDate, and what ReadFileName does with a date: daily shows. The
  // names are real ones, for "Days of Our Lives".
  TAirDateTests = class(TTestCase)
  private
    FMatcher: TEpisodeMatcher;
    procedure CheckDate(const AName, AIsoDate: String);
    procedure CheckName(const AName, AEpNum, ATitle, AEpName: String);
    procedure CheckResult(const AName: String; AWant: TAirDateResult);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure OneWayToReadIt;
    procedure DayOrMonthFirst;
    procedure DayOfWeekDecides;
    procedure AmbiguousIsNotGuessed;
    procedure NotDates;
    procedure DateAloneIsTheEpisodeNumber;
    procedure DateWithMarkerStartsEpisodeName;
    procedure DateFirstMarkerLast;
    procedure NumberAndDateEitherWay;
    procedure SpaceInsideMarker;
    procedure DateBeforeTitle;
    procedure AmbiguousGivesNoEpisodeNumber;
    procedure FolderDateIsNotUsed;
    procedure IsoDateIsValidEpisodeNumber;
  end;

  // TEpsPagePlan: which episode pages a lookup downloads ahead.
  TEpsPagePlanTests = class(TTestCase)
  private
    function Pages(const AKeys: array of String;
      const AShows: array of String): String;
  published
    procedure ShowFoundOnceIsFetched;
    procedure AmbiguousOrMissingIsNot;
    procedure LookedUpTodayIsNot;
    procedure FirstMatchGivesFolder;
    procedure SamePageOnce;
    procedure WholeKeyFirst;
    procedure FewerThanTwoIsNothing;
  end;

  // ShowSearchCandidates: what Select-a-Show starts its filter with.
  // SplitAtYear and NormalizeTitleAndYear: a show title with its year.
  TTitleYearTests = class(TTestCase)
  published
    procedure SplitsAtFirstYear;
    procedure NoYearGivesNothing;
    procedure YearOutOfRangeIsNotAYear;
    procedure NormalizeJoinsYear;
    procedure NormalizeKeepsAccentedLetters;
  end;

  TShowSearchCandidateTests = class(TTestCase)
  private
    procedure CheckList(const AWant: array of String;
      const AGot: TStringArray);
  published
    procedure TitleThenFewerWords;
    procedure ExtraWordsAfterTitle;
    procedure ReleaseFolderCutAtEpisode;
    procedure NoDuplicatesAcrossSources;
    procedure CutAtResolutionAndYear;
    procedure YearAsFirstWordKept;
    procedure ShortAndFillerWordsAlone;
    procedure NothingUsable;
  end;

implementation

procedure TEpisodeMatchingTests.SetUp;
begin
  FMatcher := TEpisodeMatcher.Create;
end;

procedure TEpisodeMatchingTests.TearDown;
begin
  FreeAndNil(FMatcher);
end;

procedure TEpisodeMatchingTests.Check(const AFile, AEpNum, AMatched,
  ATitle: String);
var
  M: TEpisodeMatch;
begin
  M := FMatcher.GetEpNumName(AFile);
  AssertTrue(AFile + ': found', M.Found);
  AssertEquals(AFile + ': EpNum', AEpNum, M.EpNum);
  AssertEquals(AFile + ': Matched', AMatched, M.Matched);
  AssertEquals(AFile + ': title', ATitle,
    FMatcher.ExtractTitleFromFilename(AFile, M.Matched));
end;

procedure TEpisodeMatchingTests.CheckNotFound(const AFile: String);
var
  M: TEpisodeMatch;
begin
  M := FMatcher.GetEpNumName(AFile);
  AssertFalse(AFile + ': found', M.Found);
  AssertEquals(AFile + ': EpNum', '', M.EpNum);
end;

procedure TEpisodeMatchingTests.SnnEnnForms;
begin
  Check('Some.Show.S01E01.terrible.naming.avi', 'S01E01', 'S01E01',
    'Some.Show');
  Check('Game of Thrones S01E01 Winter Is Coming.mkv', 'S01E01', 'S01E01',
    'Game of Thrones');
  Check('Breaking.Bad.s02e01.720p.mkv', 'S02E01', 's02e01', 'Breaking.Bad');
  Check('Show.Name.S10E100.mkv', 'S10E100', 'S10E100', 'Show.Name');
  // A double episode: the first number is the one used.
  Check('Show.Name.S01E02E03.mkv', 'S01E02', 'S01E02', 'Show.Name');
  Check('Show.Name.S02E03.720p.HDTV.x264-KILLERS.mkv', 'S02E03', 'S02E03',
    'Show.Name');
end;

procedure TEpisodeMatchingTests.OtherMarkerForms;
begin
  Check('Show S1E5 Title.mkv', 'S01E05', 'S1E5', 'Show');
  Check('Show.Name.S01.E01.mkv', 'S01E01', 'S01.E01', 'Show.Name');
  Check('Show - 1x05 - Title.avi', 'S01E05', '1x05', 'Show');
  Check('days.of.our.lives.51x152_720.mkv', 'S51E152', '51x152',
    'days.of.our.lives');
  Check('days.of.our.lives.51e151_sd.mkv', 'S51E151', '51e151',
    'days.of.our.lives');
  Check('show.name.101.hdtv.mkv', 'S01E01', '101', 'show.name');
end;

procedure TEpisodeMatchingTests.TitleBeforeNonStandardMarker;
begin
  // The title is everything before the marker as the file writes it. It
  // used to be looked for as the normalised S03E01, which isn't in this
  // name, so the whole name came back as the show's title.
  Check('The.Office.3x01.Gay.Witch.Hunt.mp4', 'S03E01', '3x01',
    'The.Office');
end;

procedure TEpisodeMatchingTests.ResolutionsAndCodecsAreNotEpisodes;
begin
  CheckNotFound('Show.Name.1080p.x264.mkv');
  CheckNotFound('Show.Name.10x264.mkv');
  Check('Show.Name.S01E01.1920x1080.mkv', 'S01E01', 'S01E01', 'Show.Name');
  Check('Show.Name.S01E01.1080p.WEB-DL.DDP5.1.H.264-NTb.mkv', 'S01E01',
    'S01E01', 'Show.Name');
end;

procedure TEpisodeMatchingTests.NoMarker;
begin
  CheckNotFound('random.file.name.mkv');
  CheckNotFound('episode_1_season_2_bad_quality.mp4');
  CheckNotFound('');
end;

procedure TEpisodeMatchingTests.YearReadAsEpisode;
begin
  // Deliberate (see TEpisodeMatcher.IsKnownNonEpisodeToken): a bare year
  // is read as SxxEyy rather than risk missing a real season 19 or 20.
  Check('Movie.2019.1080p.mkv', 'S20E19', '2019', 'Movie');
end;

procedure TEpisodeMatchingTests.EpisodeNameAfterMarker;

  procedure CheckName(const AFile, AName: String);
  begin
    AssertEquals(AFile, AName, FMatcher.ExtractEpisodeName(AFile,
      FMatcher.GetEpNumName(AFile).Matched));
  end;

begin
  // Everything after the marker, less separators and the extension. This
  // always came back '' before: SearchBuf was searching backwards.
  CheckName('Game of Thrones S01E01 Winter Is Coming.mkv', 'Winter Is Coming');
  CheckName('The.Office.3x01.Gay.Witch.Hunt.mp4', 'Gay.Witch.Hunt');
  CheckName('Show - 1x05 - Title.avi', 'Title');
  CheckName('Show.Name.S01E01.mkv', '');
  // Whatever follows, technical tags included: it's what the file says.
  CheckName('Breaking.Bad.s02e01.720p.mkv', '720p');
end;

procedure TReadFileNameTests.SetUp;
begin
  FMatcher := TEpisodeMatcher.Create;
end;

procedure TReadFileNameTests.TearDown;
begin
  FMatcher.Free;
end;

procedure TReadFileNameTests.NameGivesAll;
var
  P: TFileNameParts;
begin
  P := FMatcher.ReadFileName('/tv/Game of Thrones S01E01 Winter Is Coming.mkv',
    'Game of Thrones S01E01 Winter Is Coming.mkv', True);
  AssertEquals('S01E01', P.EpNum);
  AssertEquals('', P.BadEpNum);
  AssertTrue(P.HasEpName);
  AssertEquals('Winter Is Coming', P.EpName);
  AssertEquals('Game of Thrones', P.Title);
end;

procedure TReadFileNameTests.FolderGivesEpisodeNumber;
var
  P: TFileNameParts;
begin
  // The name has no marker; the folder it was dropped from has.
  P := FMatcher.ReadFileName('/tv/Show.S02E03/video.mkv', 'video.mkv', True);
  AssertEquals('S02E03', P.EpNum);
  AssertEquals('video', P.Title);
end;

procedure TReadFileNameTests.NotesAreLeftOut;
var
  P: TFileNameParts;
begin
  P := FMatcher.ReadFileName('', 'Show S59E12 Pilot {2x03 flashback}.mkv',
    True);
  AssertEquals('S59E12', P.EpNum);
  AssertEquals('Pilot', P.EpName);
  AssertEquals('Show', P.Title);
  // Before the number, a date and a number in it.
  P := FMatcher.ReadFileName('', 'Show {S01E01 2015-06-07} S59E12.mkv', True);
  AssertEquals('S59E12', P.EpNum);
  AssertEquals('', P.EpName);
  AssertEquals('Show', P.Title);
  // A daily show's file as filey names it, looked up again.
  P := FMatcher.ReadFileName('',
    'Show 2016-03-17 Ep. #12804 S51E126 {Tony gets shot}.mkv', True);
  AssertEquals('2016-03-17', P.EpNum);
  AssertEquals('Ep. #12804 S51E126', P.EpName);
  AssertEquals('Show', P.Title);
end;

procedure TReadFileNameTests.FolderDigitsAreNotEpisodes;
const
  DIR = '/mnt/5E2DD3F5241A3DF1/Videos/Even Stevens 1/';
var
  P: TFileNameParts;
begin
  // The drive's volume ID has 5241 in it: every file came out as S52E41.
  P := FMatcher.ReadFileName(DIR + 'Even.Stevens.101.Swap.Com.DVDrip.avi',
    'Even.Stevens.101.Swap.Com.DVDrip.avi', True);
  AssertEquals('S01E01', P.EpNum);
  AssertEquals('Even.Stevens', P.Title);
  AssertEquals('Swap.Com.DVDrip', P.EpName);
  P := FMatcher.ReadFileName(DIR + 'Even.Stevens.107r.Foodzilla.avi',
    'Even.Stevens.107r.Foodzilla.avi', True);
  AssertEquals('S01E07', P.EpNum);
  // Nor with nothing in the name to use instead.
  P := FMatcher.ReadFileName(DIR + 'video.avi', 'video.avi', True);
  AssertEquals('', P.EpNum);
  // 41E123 looks like 51e152, but not inside a longer code.
  P := FMatcher.ReadFileName('/mnt/5A41E123F5241A3D/video.avi', 'video.avi',
    True);
  AssertEquals('', P.EpNum);
end;

procedure TReadFileNameTests.NameBeforeFolder;
var
  P: TFileNameParts;
begin
  P := FMatcher.ReadFileName('/tv/Show.S01E01-E21/Show.S01E07.mkv',
    'Show.S01E07.mkv', True);
  AssertEquals('S01E07', P.EpNum);
end;

procedure TReadFileNameTests.OtherFilesGiveNoEpisodeNumber;
var
  P: TFileNameParts;
begin
  P := FMatcher.ReadFileName('Show.S01E01.Pilot.nfo', 'Show.S01E01.Pilot.nfo',
    False);
  AssertEquals('no number', '', P.EpNum);
  // The name and title are still read.
  AssertTrue(P.HasEpName);
  AssertEquals('Pilot', P.EpName);
  AssertEquals('Show', P.Title);
end;

procedure TReadFileNameTests.NoMarkerGivesTitleOnly;
var
  P: TFileNameParts;
begin
  P := FMatcher.ReadFileName('random.file.name.mkv', 'random.file.name.mkv',
    True);
  AssertEquals('', P.EpNum);
  AssertFalse('EPNAME left alone', P.HasEpName);
  AssertEquals('random.file.name', P.Title);
end;

procedure TReadFileNameTests.BlankEpisodeNameStillSet;
var
  P: TFileNameParts;
begin
  P := FMatcher.ReadFileName('Show.Name.S01E01.mkv', 'Show.Name.S01E01.mkv',
    True);
  AssertEquals('S01E01', P.EpNum);
  AssertTrue('EPNAME cleared', P.HasEpName);
  AssertEquals('', P.EpName);
end;

procedure TReadFileNameTests.NothingGivenNothingRead;
var
  P: TFileNameParts;
begin
  P := FMatcher.ReadFileName('', '', True);
  AssertEquals('', P.EpNum);
  AssertFalse(P.HasEpName);
  AssertEquals('', P.Title);
end;

{ TAirDateTests }

procedure TAirDateTests.SetUp;
begin
  FMatcher := TEpisodeMatcher.Create;
end;

procedure TAirDateTests.TearDown;
begin
  FreeAndNil(FMatcher);
end;

procedure TAirDateTests.CheckDate(const AName, AIsoDate: String);
var
  D: TAirDate;
begin
  AssertTrue(AName + ': found', FindAirDate(AName, D) = adrFound);
  AssertEquals(AName, AIsoDate, D.IsoDate);
end;

procedure TAirDateTests.CheckName(const AName, AEpNum, ATitle,
  AEpName: String);
var
  P: TFileNameParts;
begin
  P := FMatcher.ReadFileName('/tv/' + AName, AName, True);
  AssertEquals(AName + ': EpNum', AEpNum, P.EpNum);
  AssertEquals(AName + ': BadEpNum', '', P.BadEpNum);
  AssertEquals(AName + ': title', ATitle, P.Title);
  AssertEquals(AName + ': EpName', AEpName, P.EpName);
end;

procedure TAirDateTests.CheckResult(const AName: String;
  AWant: TAirDateResult);
var
  D: TAirDate;
begin
  AssertEquals(AName, Ord(AWant), Ord(FindAirDate(AName, D)));
  if AWant <> adrFound then AssertEquals(AName, '', D.IsoDate);
end;

procedure TAirDateTests.OneWayToReadIt;
begin
  CheckDate('Days.of.Our.Lives.2016.06.07.720p.NBC.WEBRip.mkv', '2016-06-07');
  CheckDate('Days Of Our Lives - S53 E111 [13289] - 2018-03-01.srt',
    '2018-03-01');
  CheckDate('Days of our Lives Monday, November 2, 2015.mp4', '2015-11-02');
  CheckDate('Days of our Lives Wednesday,October 14, 2015.mp4', '2015-10-14');
  CheckDate('S59E225.Friday.July.5.2024.1080p.PCOK.mkv', '2024-07-05');
  CheckDate('Days of our Lives Tuesday 13 October 2015.mp4', '2015-10-13');
end;

procedure TAirDateTests.DayOrMonthFirst;
begin
  CheckDate('days.of.our.lives.10.19.15.mkv', '2015-10-19');
  CheckDate('days.of.our.lives.720p.10.22.15.mkv', '2015-10-22');
  CheckDate('Show 21-09-2015.mp4', '2015-09-21');
  CheckDate('Show 09-21-2015.mp4', '2015-09-21');
  CheckDate('Show 05-05-2015.mp4', '2015-05-05');
end;

procedure TAirDateTests.DayOfWeekDecides;
begin
  // 1 October was a Thursday, 10 January a Saturday.
  CheckDate('09Days of our Lives Thursday,  1 - 10 - 2015.mp4', '2015-10-01');
  CheckDate('Show Saturday 1-10-2015.mp4', '2015-01-10');
  CheckDate('02Days of our Lives Tuesday, 22 -09 -  2015.mp4', '2015-09-22');
end;

procedure TAirDateTests.AmbiguousIsNotGuessed;
begin
  CheckResult('Show 05-06-2015.mp4', adrAmbiguous);
  CheckResult('Show.10.11.12.mkv', adrAmbiguous);
  // Neither reading is a Monday.
  CheckResult('Show Monday 05-06-2015.mp4', adrAmbiguous);
end;

procedure TAirDateTests.NotDates;
begin
  CheckResult('', adrNone);
  CheckResult('Movie.2019.1080p.mkv', adrNone);
  CheckResult('Show.S01E01.1080p.WEB-DL.DDP5.1.H.264-NTb.mkv', adrNone);
  CheckResult('Show.2016.13.45.mkv', adrNone);
  CheckResult('Show.99.99.99.mkv', adrNone);
  CheckResult('Show.12016.06.071.mkv', adrNone);
end;

procedure TAirDateTests.DateAloneIsTheEpisodeNumber;
begin
  // Used to be S20E16, like every other date in 2016.
  CheckName('Days.of.Our.Lives.2016.06.07.720p.NBC.WEBRip.x264-RTN.mkv',
    '2016-06-07', 'Days.of.Our.Lives', '');
  CheckName('days.of.our.lives.720p.10.22.15.mkv', '2015-10-22',
    'days.of.our.lives', '');
  CheckName('Days of our Lives Monday, November 2, 2015.mp4', '2015-11-02',
    'Days of our Lives', '');
  CheckName('Late.Show.2016.06.07.Tom.Hanks.720p.HDTV.x264-GRP.mkv',
    '2016-06-07', 'Late.Show', 'Tom Hanks');
end;

procedure TAirDateTests.DateWithMarkerStartsEpisodeName;
begin
  CheckName('Days.of.our.Lives.S59E225.Friday.July.5.2024.1080p.PCOK.' +
    'WEB-DL.AAC2.0.H.264-ZdS.mkv', 'S59E225', 'Days.of.our.Lives',
    '2024-07-05');
  // The date in front of the marker.
  CheckName('Show.2016.06.07.S01E02.Pilot.mkv', 'S01E02', 'Show',
    '2016-06-07 Pilot');
end;

procedure TAirDateTests.DateFirstMarkerLast;
begin
  // filey's own names, read back as they were made.
  CheckName('Days of Our Lives 2016-03-17 Ep. #12804 S51E126.mkv',
    '2016-03-17', 'Days of Our Lives', 'Ep. #12804 S51E126');
  CheckName('Days of Our Lives 2016-03-17 Ep. #12804 S51E126 720p h264 ' +
    'AAC-spamTV.mkv', '2016-03-17', 'Days of Our Lives',
    'Ep. #12804 S51E126');
  CheckName('Days of Our Lives 2016-03-17 Ep. #12804 S51E126-spamTV.mkv',
    '2016-03-17', 'Days of Our Lives', 'Ep. #12804 S51E126');
  CheckName('Days.of.Our.Lives.2016-03-17.Ep.#12804.S51E126.720p.mkv',
    '2016-03-17', 'Days.of.Our.Lives', 'Ep #12804 S51E126');
  CheckName('Days of Our Lives 2016-09-21 Ep. #12924 S52E003.mkv',
    '2016-09-21', 'Days of Our Lives', 'Ep. #12924 S52E03');
  CheckName('Days.of.our.Lives.S52E003.WEB.x264-ROFL.mkv', 'S52E03',
    'Days.of.our.Lives', 'WEB.x264-ROFL');
  CheckName('Days of Our Lives 2016-03-17 S51E126.mkv', '2016-03-17',
    'Days of Our Lives', 'S51E126');
end;

procedure TAirDateTests.NumberAndDateEitherWay;

  procedure Check(const AEpNum, AEpName, ANumber, ADate: String);
  var
    sDate, sNumber: String;
  begin
    SplitNumberAndDate(AEpNum, AEpName, sNumber, sDate);
    AssertEquals(AEpNum + ' ' + AEpName, ANumber, sNumber);
    AssertEquals(AEpNum + ' ' + AEpName, ADate, sDate);
  end;

begin
  Check('S51E126', '2016-03-17 Ep. #12804', 'S51E126', '2016-03-17');
  Check('2016-03-17', 'Ep. #12804 S51E126', 'S51E126', '2016-03-17');
  Check('2016-03-17', 'S51E126', 'S51E126', '2016-03-17');
  Check('2016-03-17', 'Ep. #12804', '', '2016-03-17');
  Check('S01E02', 'Pilot', 'S01E02', '');
  Check('', '', '', '');
end;

procedure TAirDateTests.SpaceInsideMarker;
begin
  CheckName('Days Of Our Lives - S53 E111 [13289] - 2018-03-01.mp4',
    'S53E111', 'Days Of Our Lives', '2018-03-01 [13289]');
  CheckName('Days Of Our Lives - S54 E11 [13442] - 2018-10-08.mp4',
    'S54E11', 'Days Of Our Lives', '2018-10-08 [13442]');
  CheckName('Days Of Our Lives - S54 E2 [13433] - 2018-09-25.srt',
    'S54E02', 'Days Of Our Lives', '2018-09-25 [13433]');
end;

procedure TAirDateTests.DateBeforeTitle;
begin
  CheckName('Monday, November 16, 2015 from Days of our Lives on NBC.com.mp4',
    '2015-11-16', 'from Days of our Lives on NBC.com', '');
  // Nothing but a date: no show, so no episode either.
  CheckName('February_19_2026.mp4', '', 'February_19_2026', '');
end;

procedure TAirDateTests.AmbiguousGivesNoEpisodeNumber;
var
  P: TFileNameParts;
begin
  // Not S20E15 either.
  P := FMatcher.ReadFileName('Show 05-06-2015.mp4', 'Show 05-06-2015.mp4',
    True);
  AssertEquals('', P.EpNum);
  AssertFalse(P.HasEpName);
  AssertEquals('Show 05-06-2015', P.Title);
end;

procedure TAirDateTests.FolderDateIsNotUsed;
var
  P: TFileNameParts;
begin
  // As likely the day it was downloaded as the day it aired.
  P := FMatcher.ReadFileName('/tv/2016-06-07/video.mkv', 'video.mkv', True);
  AssertEquals('', P.EpNum);
end;

procedure TAirDateTests.IsoDateIsValidEpisodeNumber;
begin
  AssertTrue(FMatcher.ValidateEpisodeNumber('2016-06-07'));
  AssertFalse(FMatcher.ValidateEpisodeNumber('2016-13-07'));
  AssertFalse(FMatcher.ValidateEpisodeNumber('2016.06.07'));
end;

const
  TODAY = '20261207';
  BASE = 'https://epguides.com/';

// AShows: SEARCHTHIS, DIRECTORY, LOOKUPDATE for each show in turn. The
// pages, comma-separated.
function TEpsPagePlanTests.Pages(const AKeys: array of String;
  const AShows: array of String): String;
var
  i: Integer;
  Keys, URLs: TStringList;
  Plan: TEpsPagePlan;
begin
  Keys := TStringList.Create;
  try
    for i := 0 to High(AKeys) do Keys.Add(AKeys[i]);
    Plan := TEpsPagePlan.Create(Keys);
    try
      i := 0;
      while i + 2 <= High(AShows) do
      begin
        Plan.AddShow(AShows[i], AShows[i + 1], AShows[i + 2]);
        Inc(i, 3);
      end;
      URLs := Plan.PagesToFetch(TODAY, BASE);
      try
        Result := URLs.CommaText;
      finally
        URLs.Free;
      end;
    finally
      Plan.Free;
    end;
  finally
    Keys.Free;
  end;
end;

procedure TEpsPagePlanTests.ShowFoundOnceIsFetched;
begin
  AssertEquals(BASE + 'Alpha/,' + BASE + 'Beta/',
    Pages(['alpha', 'beta'], ['the alpha show', 'Alpha', '20260101',
    'BETA', 'Beta', '']));
end;

procedure TEpsPagePlanTests.AmbiguousOrMissingIsNot;
begin
  // 'alpha' is in two shows, 'gamma' in none, 'beta' and 'delta' once.
  AssertEquals(BASE + 'Beta/,' + BASE + 'Delta/',
    Pages(['alpha', 'beta', 'gamma', 'delta'], ['alpha one', 'A1', '',
    'alpha two', 'A2', '', 'beta', 'Beta', '', 'delta', 'Delta', '']));
  // A show with no folder can't be fetched either.
  AssertEquals('', Pages(['alpha', 'beta'], ['alpha', 'Alpha', '',
    'beta', '  ', '']));
  // Nor can one of TVmaze's from epguides.
  AssertEquals('', Pages(['alpha', 'beta'], ['alpha', 'Alpha', '',
    'beta', 'tvmaze:812', '']));
end;

procedure TEpsPagePlanTests.LookedUpTodayIsNot;
begin
  AssertEquals('', Pages(['alpha', 'beta'], ['alpha', 'Alpha', TODAY,
    'beta', 'Beta', '']));
  AssertEquals(BASE + 'Alpha/,' + BASE + 'Beta/',
    Pages(['alpha', 'beta'], ['alpha', 'Alpha', ' 20261206 ',
    'beta', 'Beta', '']));
end;

procedure TEpsPagePlanTests.FirstMatchGivesFolder;
begin
  // Trimmed, from the first show that matched.
  AssertEquals(BASE + 'Alpha/,' + BASE + 'Beta/',
    Pages(['alpha', 'beta'], ['alpha', ' Alpha ', '', 'beta', 'Beta', '']));
end;

procedure TEpsPagePlanTests.SamePageOnce;
begin
  // Two keys found in the same show: one page, then too few to bother.
  AssertEquals('', Pages(['alpha', 'show'], ['alpha show', 'Alpha', '']));
  AssertEquals(BASE + 'Alpha/,' + BASE + 'Beta/',
    Pages(['alpha', 'show', 'beta'], ['alpha show', 'Alpha', '',
    'beta', 'Beta', '']));
end;

procedure TEpsPagePlanTests.WholeKeyFirst;
begin
  // As SEARCHTHIS holds them. "reacher" is in both, but whole only in
  // Reacher's, so both pages are fetched.
  AssertEquals(BASE + 'Preacher/,' + BASE + 'Reacher/',
    Pages(['preacher', 'reacher'], ['|PREACHER|PREACHER|', 'Preacher', '',
    '|REACHER|REACHER|', 'Reacher', '']));
  // Two shows have it whole: neither is fetched.
  AssertEquals('', Pages(['office', 'alpha'], ['|OFFICE|OFFICEUK|',
    'OfficeUK', '', '|OFFICE|OFFICE_2001|', 'Office_2001', '',
    '|ALPHA|ALPHA|', 'Alpha', '']));
end;

procedure TEpsPagePlanTests.FewerThanTwoIsNothing;
begin
  AssertEquals('', Pages(['alpha'], ['alpha', 'Alpha', '']));
  AssertEquals('', Pages([], []));
end;

procedure TEpisodeMatchingTests.BuildEpisodeNumber;
begin
  AssertEquals('S01E05', FMatcher.BuildEpisodeNumber('1', '5', True, True));
  AssertEquals('S10E12', FMatcher.BuildEpisodeNumber('10', '12', True, True));
  AssertEquals('S1E5', FMatcher.BuildEpisodeNumber('1', '5', False, False));
end;

procedure TEpisodeMatchingTests.FormatEpStr;
begin
  AssertEquals('S01E05', FMatcher.FormatEpStr('s1e5'));
  AssertEquals('S01E05', FMatcher.FormatEpStr('1x05'));
  AssertEquals('S01E05', FMatcher.FormatEpStr('S01E05'));
  AssertEquals('2018-03-01', FMatcher.FormatEpStr('2018-03-01'));
end;

procedure TEpisodeMatchingTests.ValidateEpisodeNumber;
begin
  AssertTrue(FMatcher.ValidateEpisodeNumber('S01E05'));
  AssertFalse(FMatcher.ValidateEpisodeNumber('X'));
  AssertFalse(FMatcher.ValidateEpisodeNumber(''));
end;

procedure TShowSearchCandidateTests.CheckList(const AWant: array of String;
  const AGot: TStringArray);
var
  i: Integer;
  sGot: String;
begin
  sGot := String.Join(' | ', AGot);
  AssertEquals('how many in: ' + sGot, Length(AWant), Length(AGot));
  for i := 0 to High(AWant) do
    AssertEquals('item ' + IntToStr(i) + ' of: ' + sGot, AWant[i], AGot[i]);
end;

procedure TShowSearchCandidateTests.TitleThenFewerWords;
begin
  CheckList(['Doctor Who Confidential', 'DoctorWhoConfidential',
    'Doctor Who', 'DoctorWho', 'Doctor'],
    ShowSearchCandidates(['Doctor Who Confidential']));
end;

procedure TShowSearchCandidateTests.ExtraWordsAfterTitle;
begin
  // A title with words after it that aren't part of any show's name: the
  // list works down to "Partners", which three shows are called.
  CheckList(['Partners The Institute', 'PartnersTheInstitute',
    'Partners The', 'PartnersThe', 'Partners'],
    ShowSearchCandidates(['Partners The Institute',
    'Partners.The.Institute.S02E04.Truth.and.Consequences.1080p.AMZN.WEB-DL.DD+5.1.H.264-playWEB']));
end;

procedure TShowSearchCandidateTests.ReleaseFolderCutAtEpisode;
begin
  CheckList(['THE INSTITUTE', 'THEINSTITUTE', 'INSTITUTE'],
    ShowSearchCandidates(['',
    'THE.INSTITUTE.S02E04.TRUTH.1080p.AMZN.WEB-DL.DD5.1.H.264-PLAYWEB']));
end;

procedure TShowSearchCandidateTests.NoDuplicatesAcrossSources;
begin
  CheckList(['The Institute', 'TheInstitute', 'Institute'],
    ShowSearchCandidates(['The Institute', 'THE.INSTITUTE.S02E04']));
end;

procedure TShowSearchCandidateTests.CutAtResolutionAndYear;
begin
  CheckList(['Zoo'], ShowSearchCandidates(['Zoo 2015 1080p']));
  CheckList(['Fargo'], ShowSearchCandidates(['Fargo_720p_2x04']));
  CheckList(['Fargo'], ShowSearchCandidates(['Fargo S03']));
end;

procedure TShowSearchCandidateTests.YearAsFirstWordKept;
begin
  CheckList(['1923'], ShowSearchCandidates(['1923.S01E01']));
end;

procedure TShowSearchCandidateTests.ShortAndFillerWordsAlone;
begin
  CheckList(['Up North', 'UpNorth'], ShowSearchCandidates(['Up North']));
  CheckList(['The Of', 'TheOf'], ShowSearchCandidates(['The Of']));
end;

procedure TShowSearchCandidateTests.NothingUsable;
begin
  CheckList([], ShowSearchCandidates(['', 'S01E01', '...']));
end;

{ TTitleYearTests }

procedure TTitleYearTests.SplitsAtFirstYear;
var
  sYear, sTitle, sEpName: String;
begin
  AssertTrue(SplitAtYear('Partners (2012).S01E01.Pilot.mkv', sYear, sTitle,
    sEpName));
  AssertEquals('2012', sYear);
  AssertEquals('Partners (', sTitle);
  AssertEquals(').S01E01.Pilot.mkv', sEpName);
  // Only as far as the next year.
  AssertTrue(SplitAtYear('Show.1999.Party.2000.mkv', sYear, sTitle, sEpName));
  AssertEquals('1999', sYear);
  AssertEquals('Show.', sTitle);
  AssertEquals('.Party.', sEpName);
end;

procedure TTitleYearTests.NoYearGivesNothing;
var
  sYear, sTitle, sEpName: String;
begin
  sYear := 'x';
  sTitle := 'x';
  sEpName := 'x';
  AssertFalse(SplitAtYear('Show.S01E01.mkv', sYear, sTitle, sEpName));
  AssertEquals('', sYear);
  AssertEquals('', sTitle);
  AssertEquals('', sEpName);
  AssertFalse('blank', SplitAtYear('', sYear, sTitle, sEpName));
end;

procedure TTitleYearTests.YearOutOfRangeIsNotAYear;
var
  sYear, sTitle, sEpName: String;
begin
  AssertFalse(SplitAtYear('Show.1899.mkv', sYear, sTitle, sEpName));
  AssertFalse(SplitAtYear('Show.2100.mkv', sYear, sTitle, sEpName));
end;

procedure TTitleYearTests.NormalizeJoinsYear;
begin
  AssertEquals('Partners_2012', NormalizeTitleAndYear('Partners (2012'));
  AssertEquals('Show_1999', NormalizeTitleAndYear('Show.1999'));
  // A lone '.' goes, a lone '(' becomes '_', spaces and others go.
  AssertEquals('ABC_x-y', NormalizeTitleAndYear('A.B C(x-y!'));
  AssertEquals('', NormalizeTitleAndYear(''));
end;

procedure TTitleYearTests.NormalizeKeepsAccentedLetters;
begin
  AssertEquals('Café_2019', NormalizeTitleAndYear('Café.2019'));
end;

initialization
  RegisterTest(TEpisodeMatchingTests);
  RegisterTest(TShowSearchCandidateTests);
  RegisterTest(TTitleYearTests);
  RegisterTest(TReadFileNameTests);
  RegisterTest(TAirDateTests);
  RegisterTest(TEpsPagePlanTests);

end.
