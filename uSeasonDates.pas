{ Filey - uSeasonDates.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uSeasonDates

   The date an episode aired, from its number, for a show TVmaze numbers by
   year: its episodes are known by date there, but files are named S51E126.
   Given the date season 51 began, the 126th date from there on is it.

   seasons.txt has those dates, a season a line. A person can edit it, and
   add shows; it is read again each time. Seasons it hasn't got come from
   BUILT_IN. Tested in tests/tcSeasonDates.pas.
============================================================================== }

unit uSeasonDates;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  SEASONS_TXT = 'seasons.txt';

type
  TSeasonDates = class
  private
    FFileName: String;
    FLines: TStringList; // seasons.txt's, then BUILT_IN's
    procedure Load;
    // The date ATitle's season ASeason began, or ''.
    function SeasonStart(const ATitle: String; ASeason: Integer): String;

  public
    constructor Create(const AFileName: String);
    // The date ATitle's episode AEpNum (S51E126) aired. ADates has the date
    // of each of the show's episodes (2016-03-17), sorted. '' if that can't
    // be told: the season's start isn't known, or isn't in ADates, or the
    // season hasn't that many episodes.
    function AirDate(const ATitle, AEpNum: String; ADates: TStrings): String;
    // Makes seasons.txt, with what BUILT_IN has, if it isn't there.
    procedure CreateFile;
    destructor Destroy; override;
    property FileName: String read FFileName;
  end;

implementation

uses
  DateUtils, uEpisodeMatching, uManagedUtils, uSmart, uUtils;

const
  HEADER = 'title,season,first episode aired';
  // TheTVDB's and Rotten Tomatoes' dates; and 372 files with both a number
  // and a date, in seasons 53, 54, 59 and 60, agree.
  BUILT_IN: array[0..10] of String = (
    '"Days of Our Lives",51,2015-09-21',
    '"Days of Our Lives",52,2016-09-19',
    '"Days of Our Lives",53,2017-09-25',
    '"Days of Our Lives",54,2018-09-24',
    '"Days of Our Lives",55,2019-09-23',
    '"Days of Our Lives",56,2020-09-21',
    '"Days of Our Lives",57,2021-09-20',
    '"Days of Our Lives",58,2022-09-19',
    '"Days of Our Lives",59,2023-08-28',
    '"Days of Our Lives",60,2024-08-26',
    '"Days of Our Lives",61,2025-08-25');

  { TSeasonDates }

constructor TSeasonDates.Create(const AFileName: String);
begin
  inherited Create;
  FFileName := AFileName;
  FLines := TStringList.Create;
end;

function TSeasonDates.AirDate(const ATitle, AEpNum: String;
  ADates: TStrings): String;
var
  i, iE, iEpisode, iSeason: Integer;
  sNext, sStart: String;
begin
  Result := '';
  iE := Pos('E', UpperCase(AEpNum));
  if (iE < 3) or (UpCase(AEpNum[1]) <> 'S') then Exit;
  iSeason := StrToIntDef(Copy(AEpNum, 2, iE - 2), 0);
  iEpisode := StrToIntDef(Copy(AEpNum, iE + 1, MaxInt), 0);
  if (iSeason < 1) or (iEpisode < 1) then Exit;
  Load;
  sStart := SeasonStart(ATitle, iSeason);
  if sStart = '' then Exit;
  i := ADates.IndexOf(sStart);
  if (i < 0) or (i + iEpisode > ADates.Count) then Exit;
  Result := ADates[i + iEpisode - 1];
  // ISO dates sort as text. With no next season to stop at, a year is all
  // a season can be.
  sNext := SeasonStart(ATitle, iSeason + 1);
  if sNext = '' then sNext :=
      FormatDateTime('yyyy"-"mm"-"dd',
      IncYear(ScanDateTime('yyyy"-"mm"-"dd', sStart)));
  if Result >= sNext then Result := '';
end;

procedure TSeasonDates.CreateFile;
var
  Lines: TSmartStrings;
begin
  if FileExists(FFileName) then Exit;
  Lines.Value.Add(HEADER);
  Lines.Value.AddStrings(BUILT_IN);
  Lines.Value.SaveToFile(FFileName);
end;

procedure TSeasonDates.Load;
begin
  FLines.Clear;
  if FileExists(FFileName) then FLines.LoadFromFile(FFileName);
  FLines.AddStrings(BUILT_IN);
end;

function TSeasonDates.SeasonStart(const ATitle: String;
  ASeason: Integer): String;
var
  Fields: TSmartStrings;
  i: Integer;
begin
  Fields.Value.StrictDelimiter := True;
  Fields.Value.Delimiter := ',';
  for i := 0 to FLines.Count - 1 do
  begin
    Fields.Value.DelimitedText := FLines[i];
    if (Fields.Value.Count < 3) or
      (StrToIntDef(Trim(Fields.Value[1]), 0) <> ASeason) or
      (Fields.Value[0].Key <> ATitle.Key) then Continue;
    Result := Trim(Fields.Value[2]);
    if IsIsoDate(Result) then Exit;
  end;
  Result := '';
end;

destructor TSeasonDates.Destroy;
begin
  FLines.Free;
  inherited Destroy;
end;

end.
