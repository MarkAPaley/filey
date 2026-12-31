{ Filey - tcSeasonDates.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}


unit tcSeasonDates;

{ The user's own shows (uSeasonDates): myshows.txt as shows are added, changed
  and deleted, and putting them into a rebuilt SHOWS.DBF. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uSeasonDates;

type
  TSeasonDatesTests = class(TTestCase)
  private
    FDates: TStringList;
    FName: String;
    FSeasons: TSeasonDates;
    procedure Check(const ATitle, AEpNum, ADate: String);
    procedure Write(const AText: String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure CountsFromSeasonStart;
    procedure StopsAtNextSeason;
    procedure StopsAtLastDate;
    procedure WhatIsNotKnownGivesNothing;
    procedure FileAddsAndOverrides;
    procedure BadLinesAreSkipped;
    procedure FileMadeOnce;
  end;

implementation

const
  DOOL = 'Days of Our Lives';

procedure TSeasonDatesTests.SetUp;
begin
  FName := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-seasons-' + IntToStr(GetProcessID) + '.txt';
  DeleteFile(FName);
  FSeasons := TSeasonDates.Create(FName);
  FDates := TStringList.Create;
  FDates.CommaText := '2015-09-18,2015-09-21,2015-09-22,2015-09-24,' +
    '2016-09-16,2016-09-19,2016-09-20';
end;

procedure TSeasonDatesTests.TearDown;
begin
  FDates.Free;
  FSeasons.Free;
  DeleteFile(FName);
end;

procedure TSeasonDatesTests.Check(const ATitle, AEpNum, ADate: String);
begin
  AssertEquals(ATitle + ' ' + AEpNum, ADate,
    FSeasons.AirDate(ATitle, AEpNum, FDates));
end;

procedure TSeasonDatesTests.Write(const AText: String);
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Text := AText;
    Lines.SaveToFile(FName);
  finally
    Lines.Free;
  end;
end;

procedure TSeasonDatesTests.CountsFromSeasonStart;
begin
  Check(DOOL, 'S51E01', '2015-09-21');
  // Nothing aired on the 23rd.
  Check(DOOL, 'S51E03', '2015-09-24');
  Check('days.of.our.lives', 'S52E02', '2016-09-20');
end;

procedure TSeasonDatesTests.StopsAtNextSeason;
begin
  Check(DOOL, 'S51E04', '2016-09-16');
  Check(DOOL, 'S51E05', '');
end;

procedure TSeasonDatesTests.StopsAtLastDate;
begin
  Check(DOOL, 'S52E03', '');
  // No season 62 is known: a year is the most a season can be.
  FDates.CommaText := '2025-08-25,2026-08-24,2026-08-25';
  Check(DOOL, 'S61E02', '2026-08-24');
  Check(DOOL, 'S61E03', '');
end;

procedure TSeasonDatesTests.WhatIsNotKnownGivesNothing;
begin
  Check(DOOL, 'S50E01', '');
  Check(DOOL, 'S53E01', ''); // not among the dates
  Check(DOOL, 'S51E00', '');
  Check(DOOL, '', '');
  Check(DOOL, '2015-09-21', '');
  Check('Some Other Show', 'S51E01', '');
end;

procedure TSeasonDatesTests.FileAddsAndOverrides;
begin
  Write('title,season,first episode aired'#10 +
    'Some Other Show, 7 , 2015-09-22'#10 +
    '"Days of Our Lives",51,2015-09-22');
  Check('Some Other Show', 'S07E02', '2015-09-24');
  Check(DOOL, 'S51E01', '2015-09-22');
  Check(DOOL, 'S52E01', '2016-09-19');
end;

procedure TSeasonDatesTests.BadLinesAreSkipped;
begin
  Write('Days of Our Lives'#10#10'Days of Our Lives,51,21/9/2015'#10 +
    ',51,2015-09-22');
  Check(DOOL, 'S51E01', '2015-09-21');
end;

procedure TSeasonDatesTests.FileMadeOnce;
var
  Lines: TStringList;
begin
  FSeasons.CreateFile;
  Check(DOOL, 'S51E01', '2015-09-21');
  Write('mine');
  FSeasons.CreateFile;
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(FName);
    AssertEquals('mine', Trim(Lines.Text));
  finally
    Lines.Free;
  end;
end;

initialization
  RegisterTest(TSeasonDatesTests);
end.
