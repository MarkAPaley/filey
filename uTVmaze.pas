{ Filey - uTVmaze.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}


{ ==============================================================================
   uTVmaze

   TVmaze.com, for shows epguides.com hasn't got, and for those whose page
   there can't be read: reading what TVmaze's API (www.tvmaze.com/api)
   answers. A show epguides hasn't got is a row of SHOWS.DBF, and a
   line of myshows.txt, whose DIRECTORY is 'tvmaze:' and its number there.

   Nothing here downloads, asks or touches a table: the form does. The API
   is free to use, under CC BY-SA, for a link back to TVmaze (the question
   the form asks shows the show's page, and the Readme names TVmaze) and at
   most 20 requests in 10 seconds; filey makes one a title, and one a day
   for a show's episodes. Tested in tests/tcTVmaze.pas.
============================================================================== }

unit uTVmaze;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uEpGuideScraping;

type
  TTVmazeShow = record
    Id: Integer;
    Name: String;
    // Name, and the year it began and who shows it, as far as known:
    //   'Days of Our Lives (1965, Peacock)'
    Description: String;
  end;
  TTVmazeShows = array of TTVmazeShow;

// The DIRECTORY of TVmaze's show AId, and the show ADirectory is; 0 if it is
// an epguides folder.
function TVmazeDirectory(AId: Integer): String;
function TVmazeId(const ADirectory: String): Integer;
// The show's page, for people; and its episodes and a search, for filey.
function TVmazePageURL(AId: Integer): String;
function TVmazeEpisodesURL(AId: Integer): String;
function TVmazeSearchURL(const ATitle: String): String;

// The shows in a search's answer whose name is ATitle, give or take case and
// punctuation (Key). TVmaze also gives near misses; those are left out.
// Empty if AJson isn't such an answer.
function ParseTVmazeSearch(const AJson, ATitle: String): TTVmazeShows;

// The episodes in a show's episode list, in its order; nil if AJson isn't
// one. EpNum is '1-5' as on an epguides page - or, for a show TVmaze numbers
// by year (season 2018), which no file's name does, the date it aired
// (2018-03-01). Two that day are one row, both names in it.
function ParseTVmazeEpisodes(const AJson: String): TEpGuideRows;

// allshows.txt gives each show's TVmaze number too: the title it has for
// show AId, or ''.
function EpguidesTitle(AAllShows: TStrings; AId: Integer): String;
// And TVmaze's number for the show in epguides folder ADirectory, or 0.
function TVmazeIdOfFolder(AAllShows: TStrings;
  const ADirectory: String): Integer;

implementation

uses
  Math, fpjson, jsonparser, jsonscanner, httpprotocol, uManagedUtils,
  uSmart, uUtils;

const
  DIRECTORY_PREFIX = 'tvmaze:';
  API_URL = 'https://api.tvmaze.com/';
  FIRST_YEAR = 1900; // a season this high is a year
  COL_TITLE = 0;
  COL_DIRECTORY = 1;
  COL_TVMAZE = 3;

type
  TJSONOwner = specialize TOwned<TJSONData>;

function EpguidesTitle(AAllShows: TStrings; AId: Integer): String;
var
  Fields: TSmartStrings;
  i: Integer;
  sId: String;
begin
  Result := '';
  if AId <= 0 then Exit;
  sId := IntToStr(AId);
  Fields.Value.StrictDelimiter := True;
  Fields.Value.Delimiter := ',';
  for i := 1 to AAllShows.Count - 1 do
  begin
    // Splitting every line would be slow; few have the number at all.
    if Pos(',' + sId + ',', AAllShows[i]) = 0 then Continue;
    Fields.Value.DelimitedText := AAllShows[i];
    if (Fields.Value.Count > COL_TVMAZE) and
      (Trim(Fields.Value[COL_TVMAZE]) = sId) then
      Exit(Trim(DecodeHTMLEntities(Fields.Value[COL_TITLE])));
  end;
end;

// AObject's object AName, or nil.
function Inner(AObject: TJSONObject; const AName: String): TJSONObject;
var
  Data: TJSONData;
begin
  Data := AObject.Find(AName);
  if Data is TJSONObject then Result := TJSONObject(Data)
  else Result := nil;
end;

// AJson as an array, which AOwner frees; nil if it isn't one.
function ParseArray(const AJson: String; var AOwner: TJSONOwner): TJSONArray;
var
  Data: TJSONData;
  Parser: TJSONParser;
begin
  Result := nil;
  Data := nil;
  Parser := TJSONParser.Create(AJson, [joUTF8]);
  try
    try
      Data := Parser.Parse;
    except
      on EParserError do Exit;
      on EJSON do Exit;
    end;
  finally
    Parser.Free;
  end;
  if not Assigned(Data) then Exit;
  AOwner.Own(Data);
  if Data is TJSONArray then Result := TJSONArray(Data);
end;

// AObject's AName as text; '' when it is missing or null.
function Text(AObject: TJSONObject; const AName: String): String;
var
  Data: TJSONData;
begin
  Result := '';
  Data := AObject.Find(AName);
  if Assigned(Data) and (Data.JSONType in [jtString, jtNumber]) then
    Result := Trim(Data.AsString);
end;

function Number(AObject: TJSONObject; const AName: String): Integer;
begin
  Result := StrToIntDef(Text(AObject, AName), 0);
end;

function ParseTVmazeEpisodes(const AJson: String): TEpGuideRows;
var
  Episode: TJSONObject;
  Episodes: TJSONArray;
  i, iSeason, n: Integer;
  Owner: TJSONOwner;
  sEpNum, sName: String;
begin
  Result := nil;
  Episodes := ParseArray(AJson, Owner);
  if not Assigned(Episodes) then Exit;
  SetLength(Result, Episodes.Count);
  n := 0;
  for i := 0 to Episodes.Count - 1 do
  begin
    if not (Episodes[i] is TJSONObject) then Continue;
    Episode := TJSONObject(Episodes[i]);
    iSeason := Number(Episode, 'season');
    sName := Text(Episode, 'name');
    if iSeason >= FIRST_YEAR then sEpNum := Text(Episode, 'airdate')
    else if Number(Episode, 'number') > 0 then
      sEpNum := Format('%d-%d', [iSeason, Number(Episode, 'number')])
    else
      sEpNum := ''; // a special
    if sEpNum = '' then Continue;
    if (iSeason >= FIRST_YEAR) and (n > 0) and
      (Result[n - 1].EpNum = sEpNum) then
    begin
      Result[n - 1].EpName := Result[n - 1].EpName + ' + ' + sName;
      Continue;
    end;
    Result[n].EpNum := sEpNum;
    Result[n].EpName := sName;
    Inc(n);
  end;
  SetLength(Result, n);
end;

function ParseTVmazeSearch(const AJson, ATitle: String): TTVmazeShows;
var
  Channel, Show: TJSONObject;
  Found: TJSONArray;
  i: Integer;
  Item: TTVmazeShow;
  Owner: TJSONOwner;
  sChannel, sYear: String;
begin
  Result := nil;
  Found := ParseArray(AJson, Owner);
  if not Assigned(Found) or (ATitle.Key = '') then Exit;
  for i := 0 to Found.Count - 1 do
  begin
    if not (Found[i] is TJSONObject) then Continue;
    Show := Inner(TJSONObject(Found[i]), 'show');
    if not Assigned(Show) then Continue;
    Item.Id := Number(Show, 'id');
    Item.Name := Text(Show, 'name');
    if (Item.Id <= 0) or (Item.Name.Key <> ATitle.Key) then Continue;
    sYear := Copy(Text(Show, 'premiered'), 1, 4);
    Channel := Inner(Show, 'network');
    if not Assigned(Channel) then Channel := Inner(Show, 'webChannel');
    sChannel := '';
    if Assigned(Channel) then sChannel := Text(Channel, 'name');
    if (sYear <> '') and (sChannel <> '') then sYear := sYear + ', ';
    Item.Description := Item.Name;
    if sYear + sChannel <> '' then
      Item.Description := Item.Name + ' (' + sYear + sChannel + ')';
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Item;
  end;
end;

function TVmazeDirectory(AId: Integer): String;
begin
  Result := DIRECTORY_PREFIX + IntToStr(AId);
end;

function TVmazeEpisodesURL(AId: Integer): String;
begin
  Result := API_URL + 'shows/' + IntToStr(AId) + '/episodes';
end;

function TVmazeId(const ADirectory: String): Integer;
var
  s: String;
begin
  Result := 0;
  s := Trim(ADirectory);
  if SameText(Copy(s, 1, Length(DIRECTORY_PREFIX)), DIRECTORY_PREFIX) then
    Result := StrToIntDef(Trim(Copy(s, Length(DIRECTORY_PREFIX) +
      1, MaxInt)), 0);
  if Result < 0 then Result := 0;
end;

function TVmazeIdOfFolder(AAllShows: TStrings;
  const ADirectory: String): Integer;
var
  Fields: TSmartStrings;
  i: Integer;
  sDir: String;
begin
  Result := 0;
  sDir := Trim(ADirectory);
  if sDir = '' then Exit;
  Fields.Value.StrictDelimiter := True;
  Fields.Value.Delimiter := ',';
  for i := 1 to AAllShows.Count - 1 do
  begin
    if Pos(sDir, AAllShows[i]) = 0 then Continue; // as in EpguidesTitle
    Fields.Value.DelimitedText := AAllShows[i];
    if (Fields.Value.Count > COL_TVMAZE) and
      (Trim(Fields.Value[COL_DIRECTORY]) = sDir) then
      Exit(Max(0, StrToIntDef(Trim(Fields.Value[COL_TVMAZE]), 0)));
  end;
end;

function TVmazePageURL(AId: Integer): String;
begin
  Result := 'https://www.tvmaze.com/shows/' + IntToStr(AId);
end;

function TVmazeSearchURL(const ATitle: String): String;
begin
  // Dots separate the words of a scene-style name.
  Result := API_URL + 'search/shows?q=' +
    HTTPEncode(Trim(StringReplace(ATitle, '.', ' ', [rfReplaceAll])));
end;

end.
