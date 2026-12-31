{ Filey - tcTVmaze.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}


unit tcTVmaze;

{ What TVmaze.com's API answers (uTVmaze): searches and episode lists, cut
  down from real ones. Nothing is downloaded. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uTVmaze, uEpGuideScraping;

type
  TTVmazeTests = class(TTestCase)
  published
    procedure DirectoryAndBack;
    procedure SearchURLIsEncoded;
    procedure OnlyTheSameNameIsFound;
    procedure SeveralWithTheName;
    procedure SeasonsByYearGoByDate;
    procedure OrdinarySeasonsAreNumbered;
    procedure AnythingElseGivesNothing;
    procedure EpguidesKnowsTheNumber;
    procedure TheNumberOfAFolder;
  end;

implementation

const
  SEARCH = '[{"score":1.6,"show":{"id":812,"name":"Days of Our Lives",' +
    '"premiered":"1965-11-08","network":null,"webChannel":{"id":347,' +
    '"name":"Peacock"}}},{"score":1.2,"show":{"id":56604,"name":' +
    '"Days of Our Lives: Beyond Salem","premiered":"2021-09-06",' +
    '"network":null,"webChannel":null}}]';

procedure TTVmazeTests.DirectoryAndBack;
begin
  AssertEquals('tvmaze:812', TVmazeDirectory(812));
  AssertEquals(812, TVmazeId('tvmaze:812'));
  AssertEquals(812, TVmazeId(' TVmaze: 812 '));
  AssertEquals(0, TVmazeId('DaysofOurLives'));
  AssertEquals(0, TVmazeId('tvmaze:'));
  AssertEquals(0, TVmazeId('tvmaze:-5'));
  AssertEquals(0, TVmazeId(''));
end;

procedure TTVmazeTests.SearchURLIsEncoded;
var
  s: String;
begin
  s := TVmazeSearchURL('Law.&.Order=Café?');
  AssertEquals('one parameter', 0, Pos('&', s));
  AssertEquals('no spaces', 0, Pos(' ', s));
  AssertTrue(s, Pos('Caf%C3%A9', s) > 0);
end;

procedure TTVmazeTests.OnlyTheSameNameIsFound;
var
  Found: TTVmazeShows;
begin
  Found := ParseTVmazeSearch(SEARCH, 'days.of.our.lives');
  AssertEquals(1, Length(Found));
  AssertEquals(812, Found[0].Id);
  AssertEquals('Days of Our Lives', Found[0].Name);
  AssertEquals('Days of Our Lives (1965, Peacock)', Found[0].Description);
  Found := ParseTVmazeSearch(SEARCH, 'Days of Our Lives Beyond Salem');
  AssertEquals(1, Length(Found));
  AssertEquals('Days of Our Lives: Beyond Salem (2021)',
    Found[0].Description);
  AssertEquals(0, Length(ParseTVmazeSearch(SEARCH, 'Days')));
  AssertEquals(0, Length(ParseTVmazeSearch(SEARCH, '')));
end;

procedure TTVmazeTests.SeveralWithTheName;
var
  Found: TTVmazeShows;
begin
  Found := ParseTVmazeSearch('[{"show":{"id":1,"name":"Élite","network":' +
    '{"name":"RTÉ"}}},{"show":{"id":2,"name":"Elite"}},{"nothing":0},5]',
    'elite');
  AssertEquals(2, Length(Found));
  AssertEquals('Élite (RTÉ)', Found[0].Description);
  AssertEquals('Elite', Found[1].Description);
end;

procedure TTVmazeTests.SeasonsByYearGoByDate;
var
  Rows: TEpGuideRows;
begin
  Rows := ParseTVmazeEpisodes('[' +
    '{"name":"Ep. #13289","season":2018,"number":43,"airdate":"2018-03-01"},' +
    '{"name":"One","season":2018,"number":44,"airdate":"2018-03-02"},' +
    '{"name":"Two","season":2018,"number":45,"airdate":"2018-03-02"},' +
    '{"name":"Undated","season":2018,"number":46,"airdate":""}]');
  AssertEquals(2, Length(Rows));
  AssertEquals('2018-03-01', Rows[0].EpNum);
  AssertEquals('Ep. #13289', Rows[0].EpName);
  AssertEquals('One + Two', Rows[1].EpName);
end;

procedure TTVmazeTests.OrdinarySeasonsAreNumbered;
var
  Rows: TEpGuideRows;
begin
  Rows := ParseTVmazeEpisodes('[' +
    '{"name":"Pilot","season":1,"number":1,"airdate":"2013-06-24"},' +
    '{"name":"Special","season":1,"number":null,"airdate":"2013-06-25"}]');
  AssertEquals(1, Length(Rows));
  AssertEquals('1-1', Rows[0].EpNum);
  AssertEquals('Pilot', Rows[0].EpName);
end;

procedure TTVmazeTests.AnythingElseGivesNothing;
var
  s: String;
begin
  for s in ['', '{}', 'null', '[', '<html>Too many requests</html>',
      '{"name":"Not Found","status":404}', '[1,"a",null]'] do
  begin
    AssertEquals(s, 0, Length(ParseTVmazeEpisodes(s)));
    AssertEquals(s, 0, Length(ParseTVmazeSearch(s, 'a')));
  end;
end;

procedure TTVmazeTests.EpguidesKnowsTheNumber;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Add('title,directory,tvrage,TVmaze,start date,end date');
    L.Add('"Other",Other,526,99,Jan 2000,');
    L.Add('"The Office (US)",Office_US,6061,526,Mar 2005,May 2013');
    AssertEquals('The Office (US)', EpguidesTitle(L, 526));
    AssertEquals('', EpguidesTitle(L, 812));
    AssertEquals('', EpguidesTitle(L, 0));
  finally
    L.Free;
  end;
end;

procedure TTVmazeTests.TheNumberOfAFolder;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Add('title,directory,tvrage,TVmaze,start date,end date');
    L.Add('"Office, The (UK)",Office_UK,1,999,Jul 2001,');
    L.Add('"Office_US",Office_US_2,2,777,Jan 2020,');
    L.Add('"The Office (US)",Office_US,6061,526,Mar 2005,May 2013');
    L.Add('"No Number",NoNumber,5,,Mar 2005,');
    AssertEquals('a comma in the title', 999, TVmazeIdOfFolder(L, 'Office_UK'));
    AssertEquals('the whole folder', 526, TVmazeIdOfFolder(L, 'Office_US'));
    AssertEquals(0, TVmazeIdOfFolder(L, 'NoNumber'));
    AssertEquals(0, TVmazeIdOfFolder(L, 'Missing'));
    AssertEquals(0, TVmazeIdOfFolder(L, ''));
  finally
    L.Free;
  end;
end;

initialization
  RegisterTest(TTVmazeTests);
end.
