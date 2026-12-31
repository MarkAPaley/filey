{ Filey - tcNewName.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcNewName;

{ How a new file name is built (uNewName): the parts in order, dots or
  spaces between words, scene-style dots in a parsed title, the
  characters Windows forbids, and the release group put back on. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uNewName;

type
  TNewNameTests = class(TTestCase)
  private
    function Parts(const ATitle, AEpNum, AEpName: String;
      const AHeight: String = ''; const ACodec: String = ''): TNameParts;
  published
    procedure DotsBetweenParts;
    procedure SpacesBetweenParts;
    procedure BlankPartsLeftOut;
    procedure ParsedTitleDotsBecomeSpaces;
    procedure NumbersAndAbbreviationsKeepTheirDots;
    procedure TitleCapitalizedAlike;
    procedure CapitalsInsideWordsKept;
    procedure SlashNeverMakesAFolder;
    procedure ReservedCharactersAsLookalikes;
    procedure ReservedCharactersLeftForUnderscores;
    procedure ReleaseGroupBeforeExtension;
    procedure NoReleaseGroupNoChange;
    procedure NotesAfterEpisodeName;
    procedure NotesAreNoReleaseGroup;
  end;

implementation

uses
  uManagedUtils;

function TNewNameTests.Parts(const ATitle, AEpNum, AEpName: String;
  const AHeight: String; const ACodec: String): TNameParts;
begin
  Result := Default(TNameParts);
  Result.Title := ATitle;
  Result.EpNum := AEpNum;
  Result.EpName := AEpName;
  Result.Height := AHeight;
  Result.Codec := ACodec;
  Result.Extension := '.mkv';
end;

procedure TNewNameTests.DotsBetweenParts;
begin
  AssertEquals('The.Show.S01E02.The.Pilot.1080p.x264.mkv',
    ComposeNewName(Parts('The Show', 'S01E02', 'The Pilot', '1080', 'x264'),
    wsDot, rcsUnderscore, False));
end;

procedure TNewNameTests.SpacesBetweenParts;
begin
  AssertEquals('The Show S01E02 The Pilot 1080p x264.mkv',
    ComposeNewName(Parts('The Show', 'S01E02', 'The Pilot', '1080', 'x264'),
    wsSpace, rcsUnderscore, False));
end;

procedure TNewNameTests.BlankPartsLeftOut;
begin
  AssertEquals('Show.S01E01.mkv', ComposeNewName(Parts('Show', 'S01E01', ''),
    wsDot, rcsUnderscore, False));
  // Runs of separators inside a part are tidied too.
  AssertEquals('Show Name S01E01.mkv',
    ComposeNewName(Parts('  Show   Name ', 'S01E01', ''), wsSpace,
    rcsUnderscore, False));
end;

procedure TNewNameTests.ParsedTitleDotsBecomeSpaces;
var
  P: TNameParts;
begin
  P := Parts('Valles.Marineris', 'S01E01', 'Part.Two');
  // Parsed from the old file name: its dots separated words.
  AssertEquals('Valles Marineris S01E01 Part Two.mkv',
    ComposeNewName(P, wsSpace, rcsUnderscore, True));
  // From epguides: a dot is part of the name.
  AssertEquals('Valles.Marineris S01E01 Part.Two.mkv',
    ComposeNewName(P, wsSpace, rcsUnderscore, False));
end;

procedure TNewNameTests.NumbersAndAbbreviationsKeepTheirDots;
begin
  AssertEquals('S.W.A.T. S01E01 Chapter 5.1.mkv',
    ComposeNewName(Parts('S.W.A.T.', 'S01E01', 'Chapter.5.1'), wsSpace,
    rcsUnderscore, True));
end;

procedure TNewNameTests.TitleCapitalizedAlike;
var
  s: String;
begin
  for s in ['days.of.our.lives', 'Days.Of.Our.Lives', 'Days of our Lives'] do
  begin
    AssertEquals(s, 'Days of Our Lives S51E152.mkv',
      ComposeNewName(Parts(s, 'S51E152', ''), wsSpace, rcsUnderscore, True));
    AssertEquals(s, 'Days.of.Our.Lives.S51E152.mkv',
      ComposeNewName(Parts(s, 'S51E152', ''), wsDot, rcsUnderscore, True));
  end;
  // Not an episode: any clip at all.
  AssertEquals('my holiday.mkv', ComposeNewName(Parts('my holiday', '', ''),
    wsSpace, rcsUnderscore, True));
  // epguides' own spelling is left as it is.
  AssertEquals('days of our Lives S51E152.mkv',
    ComposeNewName(Parts('days of our Lives', 'S51E152', ''), wsSpace,
    rcsUnderscore, False));
end;

procedure TNewNameTests.CapitalsInsideWordsKept;
begin
  AssertEquals('', CapitalizeTitle(''));
  AssertEquals('NCIS', CapitalizeTitle('NCIS'));
  AssertEquals('McLeod''s Daughters', CapitalizeTitle('McLeod''s daughters'));
  AssertEquals('S.W.A.T.', CapitalizeTitle('S.W.A.T.'));
  AssertEquals('Once.Upon.a.Time', CapitalizeTitle('once.upon.a.time'));
  AssertEquals('The Way We Get By', CapitalizeTitle('the way we get by'));
  AssertEquals('Star Trek - The Next Generation',
    CapitalizeTitle('star trek - the next generation'));
  AssertEquals('Élite', CapitalizeTitle('élite'));
end;

procedure TNewNameTests.SlashNeverMakesAFolder;
begin
  // FixWinFileName would otherwise take "Face/" for a folder.
  AssertEquals('Face_Off.S01E01.mkv',
    ComposeNewName(Parts('Face/Off', 'S01E01', ''), wsDot, rcsUnderscore,
    False));
  AssertEquals('Face' + RESERVED_LOOKALIKES[3].Lookalike + 'Off.S01E01.mkv',
    ComposeNewName(Parts('Face/Off', 'S01E01', ''), wsDot, rcsLookalike,
    False));
end;

procedure TNewNameTests.ReservedCharactersAsLookalikes;
begin
  AssertEquals(QUOTE_OPEN_LOOKALIKE + 'Hi' + QUOTE_CLOSE_LOOKALIKE +
    ' Star Trek' + RESERVED_LOOKALIKES[0].Lookalike + ' Why' +
    RESERVED_LOOKALIKES[1].Lookalike,
    ApplyReservedCharStyle('"Hi" Star Trek: Why?', rcsLookalike));
  // An opening quote after a bracket, a closing one after a letter.
  AssertEquals('(' + QUOTE_OPEN_LOOKALIKE + 'x' + QUOTE_CLOSE_LOOKALIKE + ')',
    ApplyReservedCharStyle('("x")', rcsLookalike));
  // Non-ASCII letters pass through untouched.
  AssertEquals('Café', ApplyReservedCharStyle('Café', rcsLookalike));
end;

procedure TNewNameTests.ReservedCharactersLeftForUnderscores;
begin
  AssertEquals('Star Trek: Why?',
    ApplyReservedCharStyle('Star Trek: Why?', rcsUnderscore));
  AssertEquals('Star.Trek_.S01E01.mkv',
    ComposeNewName(Parts('Star Trek:', 'S01E01', ''), wsDot, rcsUnderscore,
    False));
end;

procedure TNewNameTests.ReleaseGroupBeforeExtension;
begin
  AssertEquals('Show.S01E01-KILLERS.mkv', AppendReleaseGroup('Show.S01E01.mkv',
    'Show.S01E01.720p.HDTV.x264-KILLERS.mkv'));
end;

procedure TNewNameTests.NoReleaseGroupNoChange;
begin
  AssertEquals('Show.S01E01.mkv',
    AppendReleaseGroup('Show.S01E01.mkv', 'Show.S01E01.mkv'));
  AssertEquals('', AppendReleaseGroup('', 'Show.S01E01.720p-KILLERS.mkv'));
end;

procedure TNewNameTests.NotesAfterEpisodeName;
var
  P: TNameParts;
begin
  P := Parts('The Show', 'S01E02', 'The Pilot', '1080');
  P.Notes := '{Tony gets shot. Again}';
  AssertEquals('The Show S01E02 The Pilot {Tony gets shot. Again} 1080p.mkv',
    ComposeNewName(P, wsSpace, rcsUnderscore, False));
  // As written, even with dots between words.
  AssertEquals('The.Show.S01E02.The.Pilot.{Tony gets shot. Again}.1080p.mkv',
    ComposeNewName(P, wsDot, rcsUnderscore, True));
  // A file from Linux can have what Windows forbids.
  P.Notes := '{Who?}';
  AssertEquals('The Show S01E02 The Pilot {Who' +
    RESERVED_LOOKALIKES[1].Lookalike + '} 1080p.mkv',
    ComposeNewName(P, wsSpace, rcsLookalike, False));
end;

procedure TNewNameTests.NotesAreNoReleaseGroup;
begin
  AssertEquals('Show S01E01 {Wedding}.mkv',
    AppendReleaseGroup('Show S01E01 {Wedding}.mkv',
    'Show S01E01 (1080p) {Wedding}.mkv'));
  AssertEquals('Show S01E01 {x264-Bang}.mkv',
    AppendReleaseGroup('Show S01E01 {x264-Bang}.mkv',
    'Show S01E01 {x264-Bang}.mkv'));
  // A name filey gave: its group is still found.
  AssertEquals('Show S01E01 {Wedding}-KILLERS.mkv',
    AppendReleaseGroup('Show S01E01 {Wedding}.mkv',
    'Show S01E01 {Wedding}-KILLERS.mkv'));
end;

initialization
  RegisterTest(TNewNameTests);
end.
