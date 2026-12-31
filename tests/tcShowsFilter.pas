{ Filey - tcShowsFilter.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcShowsFilter;

{ Finding a show by filtering SHOWS.DBF (uShowsFilter.TShowsFilter), on
  a real SHOWS.DBF-shaped table in a temporary folder, its SEARCHTHIS keys
  made the way the import makes them (uShowsImport.ShowsSearchKey). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, fpcunit, testregistry, uDBF, uShowsFilter,
  uTableFields;

type
  TShowsFilterTests = class(TTestCase)
  private
    FDir: String;
    FFields: TTableFields;
    FFilter: TShowsFilter;
    FShows: TAccessDbf;
    FShuttingDown: Boolean;
    FTables: TDBFArray;
    procedure AddShow(const ATitle, ADir: String);
    function Listed: String;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure OneExactMatchIsFound;
    procedure FolderNameFindsShow;
    procedure WholeKeyBeatsSubstring;
    procedure SameTitleTwiceGivesTheBroadList;
    procedure BroadMatchIgnoresCase;
    procedure NoMatchGivesNothing;
    procedure StillWorksAfterReopen;
    procedure FirstMatchingCandidateWins;
    procedure NothingToMatchGivesNothing;
  end;

implementation

uses
  FileUtil, uShowsImport;

procedure TShowsFilterTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-showsfilter-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(FDir);
  FShows := TAccessDbf.Create(nil);
  FShows.FilePathFull := FDir;
  FShows.TableName := 'shows.dbf';
  FShows.TableLevel := 4;
  FShows.FieldDefs.Add('TITLE', ftString, 60);
  FShows.FieldDefs.Add('DIRECTORY', ftString, 60);
  FShows.FieldDefs.Add('SEARCHTHIS', ftString, 140);
  FShows.CreateTable;
  FShows.Open;
  FTables := Default(TDBFArray);
  FTables[dbShows].aDB := FShows;
  FTables[dbShows].aIsInitialized := True;
  FShuttingDown := False;
  FFields := TTableFields.Create(@FTables, @FShuttingDown);
  FFilter := TShowsFilter.Create(@FTables[dbShows], FFields);
  AddShow('Preacher', 'Preacher');
  AddShow('Reacher', 'Reacher');
  AddShow('The Office (US)', 'OfficeUS');
  AddShow('Doctor Who (2005)', 'DoctorWho_2005');
end;

procedure TShowsFilterTests.TearDown;
begin
  FFilter.Free;
  FFields.Free;
  FShows.Free;
  DeleteDirectory(FDir, False);
end;

procedure TShowsFilterTests.AddShow(const ATitle, ADir: String);
begin
  FShows.Append;
  FShows.FieldByName('TITLE').AsString := ATitle;
  FShows.FieldByName('DIRECTORY').AsString := ADir;
  FShows.FieldByName('SEARCHTHIS').AsString := ShowsSearchKey(ATitle, ADir);
  FShows.Post;
end;

// The titles SHOWS is now filtered down to, comma-separated.
function TShowsFilterTests.Listed: String;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    FShows.First;
    while not FShows.EOF do
    begin
      L.Add(FShows.FieldByName('TITLE').AsString);
      FShows.Next;
    end;
    Result := L.CommaText;
  finally
    L.Free;
  end;
end;

procedure TShowsFilterTests.OneExactMatchIsFound;
begin
  AssertEquals('The Office (US)', FFilter.Find('the office'));
  AssertEquals('filtered on the key', '"The Office (US)"', Listed);
  AssertTrue('count marked stale', FTables[dbShows].aRecCountDirty);
end;

procedure TShowsFilterTests.FolderNameFindsShow;
begin
  // SEARCHTHIS holds the folder's key as well as the title's.
  AssertEquals('Doctor Who (2005)', FFilter.Find('DoctorWho_2005'));
end;

procedure TShowsFilterTests.WholeKeyBeatsSubstring;
begin
  // "REACHER" is inside "PREACHER" too, but only Reacher has it as a
  // whole key. (It used to fall to the broad list and give Preacher.)
  AssertEquals('Reacher', FFilter.Find('Reacher'));
  AssertEquals('Reacher', Listed);
  AssertEquals('Preacher', FFilter.Find('preacher'));
  // The filter box's way: anywhere only, so both are listed.
  AssertEquals('Preacher', FFilter.Find('Reacher', False));
  AssertEquals('Preacher,Reacher', Listed);
end;

procedure TShowsFilterTests.SameTitleTwiceGivesTheBroadList;
begin
  AddShow('The Office', 'OfficeUK');
  AddShow('The Office', 'Office_2001');
  // Two shows have "THE OFFICE" whole: the broad list follows, and the
  // first show in it is given.
  AssertEquals('The Office (US)', FFilter.Find('The Office'));
  AssertEquals('"The Office (US)","The Office","The Office"', Listed);
  AssertEquals('broad filter', 'TITLE', FTables[dbShows].aFilterDescription);
  AssertEquals('its text', 'THE OFFICE', FTables[dbShows].aFilterText);
end;

procedure TShowsFilterTests.BroadMatchIgnoresCase;
begin
  FTables[dbShows].aFilterText := 'office';
  FShows.OnFilterRecord := @FFilter.TitleOrDir;
  FShows.Filtered := True;
  AssertEquals('title', '"The Office (US)"', Listed);
  FTables[dbShows].aFilterText := 'WHO_2005';
  FShows.Refresh;
  AssertEquals('folder', '"Doctor Who (2005)"', Listed);
end;

procedure TShowsFilterTests.NoMatchGivesNothing;
begin
  AssertEquals('', FFilter.Find('Babylon 5'));
  AssertEquals('', Listed);
  // A show with no folder has '||' in SEARCHTHIS; an empty key still
  // matches nothing.
  AddShow('Nowhere', '');
  AssertEquals('', FFilter.Find(''));
  AssertEquals('', Listed);
end;

procedure TShowsFilterTests.StillWorksAfterReopen;
begin
  AssertEquals('The Office (US)', FFilter.Find('the office'));
  // As ZapPackTable does: the TField objects are freed and made again.
  FShows.Close;
  FShows.Open;
  AssertEquals('Doctor Who (2005)', FFilter.Find('doctor who'));
end;

procedure TShowsFilterTests.FirstMatchingCandidateWins;
begin
  // "Doctor Who Confidential" matches nothing; "Doctor Who" does.
  AssertEquals('Doctor Who', FFilter.FirstMatching('Doctor Who Confidential',
    ''));
  AssertEquals('"Doctor Who (2005)"', Listed);
  // Then the folder's name.
  AssertEquals('THE OFFICE', FFilter.FirstMatching('',
    'THE.OFFICE.S02E04.1080p.WEB-DL'));
end;

procedure TShowsFilterTests.NothingToMatchGivesNothing;
begin
  AssertEquals('', FFilter.FirstMatching('', ''));
  AssertEquals('', FFilter.FirstMatching('Babylon 5', ''));
end;

initialization
  RegisterTest(TShowsFilterTests);
end.
