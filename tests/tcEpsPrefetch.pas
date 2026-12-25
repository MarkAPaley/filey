{ Filey - tcEpsPrefetch.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

unit tcEpsPrefetch;

{ Tests for the episode pages fetched ahead (uEpsPrefetch.TEpsPrefetch), on
  real LIST.DBF- and SHOWS.DBF-shaped tables (uDBF.SetupSchemaList,
  SetupSchemaShows) in a temporary folder: which pages it would fetch -
  only for video files still without a new name, only with two or more
  shows, not one looked up today - with SHOWS' filter put back; that
  closing stops it; and that nothing is taken
  when nothing was started. No download is made. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, dbf, fpcunit, testregistry, uDBF, uEpsPrefetch,
  uTableFields;

type
  TEpsPrefetchTests = class(TTestCase)
  private
    FDir: String;
    FFields: TTableFields;
    FPrefetch: TEpsPrefetch;
    FShuttingDown: Boolean;
    FTables: TDBFArray;
    procedure AddFile(const ATitle, ATo: String; AKind: TFileKind = fkVideo);
    procedure AddShow(const ASearchThis, ADirectory, ALookUpDate: String);
    function NewTable(const AName: String; AList: Boolean): TAccessDbf;
    function Pages: String;
    function ShuttingDown: Boolean;
    procedure ShowsFilter(DataSet: TDataSet; var Accept: Boolean);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TwoShowsAreFetched;
    procedure OneShowIsNot;
    procedure OnlyFilesStillToBeNamed;
    procedure LookedUpTodayIsNot;
    procedure ShowsFilterIsPutBack;
    procedure ClosingFetchesNothing;
    procedure NothingTakenWhenNotStarted;
  end;

implementation

uses
  FileUtil;

const
  TODAY = '20261209';
  BASE = 'https://epguides.com/';

procedure TEpsPrefetchTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-epsprefetch-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(FDir);
  FTables := Default(TDBFArray);
  FShuttingDown := False;
  FTables[dbList].aDB := NewTable('list.dbf', True);
  FTables[dbShows].aDB := NewTable('shows.dbf', False);
  FTables[dbList].aIsInitialized := True;
  FTables[dbShows].aIsInitialized := True;
  FFields := TTableFields.Create(@FTables, @FShuttingDown);
  FPrefetch := TEpsPrefetch.Create(@FTables, FFields);
  FPrefetch.OnStopping := @ShuttingDown;
end;

procedure TEpsPrefetchTests.TearDown;
begin
  FPrefetch.Free;
  FFields.Free;
  FTables[dbList].aDB.Free;
  FTables[dbShows].aDB.Free;
  DeleteDirectory(FDir, False);
end;

function TEpsPrefetchTests.NewTable(const AName: String;
  AList: Boolean): TAccessDbf;
begin
  Result := TAccessDbf.Create(nil);
  Result.FilePathFull := FDir;
  Result.TableName := AName;
  Result.TableLevel := 4;
  if AList then SetupSchemaList(Result)
  else SetupSchemaShows(Result);
  Result.CreateTable;
  Result.Open;
end;

// A LIST.DBF row: a video file (unless AKind says otherwise) with ATitle
// parsed from its name, and ATo its new name ('' while it has none).
procedure TEpsPrefetchTests.AddFile(const ATitle, ATo: String;
  AKind: TFileKind);
var
  Tbl: TDbf;
begin
  Tbl := FTables[dbList].aDB;
  Tbl.Append;
  Tbl.FieldByName('TITLE').AsString := ATitle;
  Tbl.FieldByName('TO').AsString := ATo;
  Tbl.FieldByName('TREELEVEL').AsString := FILE_KIND_CODES[AKind];
  Tbl.Post;
end;

procedure TEpsPrefetchTests.AddShow(const ASearchThis, ADirectory,
  ALookUpDate: String);
var
  Tbl: TDbf;
begin
  Tbl := FTables[dbShows].aDB;
  Tbl.Append;
  Tbl.FieldByName('TITLE').AsString := ADirectory;
  Tbl.FieldByName('SEARCHTHIS').AsString := ASearchThis;
  Tbl.FieldByName('DIRECTORY').AsString := ADirectory;
  Tbl.FieldByName('LOOKUPDATE').AsString := ALookUpDate;
  Tbl.Post;
end;

// PagesToFetch's pages, comma-separated.
function TEpsPrefetchTests.Pages: String;
var
  URLs: TStringList;
begin
  URLs := FPrefetch.PagesToFetch(TODAY, BASE);
  try
    Result := URLs.CommaText;
  finally
    URLs.Free;
  end;
end;

function TEpsPrefetchTests.ShuttingDown: Boolean;
begin
  Result := FShuttingDown;
end;

// Only shows whose folder starts with B.
procedure TEpsPrefetchTests.ShowsFilter(DataSet: TDataSet;
  var Accept: Boolean);
begin
  Accept := Copy(Trim(DataSet.FieldByName('DIRECTORY').AsString), 1, 1) = 'B';
end;

procedure TEpsPrefetchTests.TwoShowsAreFetched;
begin
  AddShow('ALPHA', 'Alpha', '');
  AddShow('BETA', 'Beta', '');
  AddShow('GAMMA', 'Gamma', '');
  AddFile('Alpha', '');
  AddFile('Beta', '');
  AddFile('Alpha', ''); // the same show again: still one page
  AssertEquals(BASE + 'Alpha/,' + BASE + 'Beta/', Pages);
end;

procedure TEpsPrefetchTests.OneShowIsNot;
begin
  AddShow('ALPHA', 'Alpha', '');
  AddShow('BETA', 'Beta', '');
  AddFile('Alpha', '');
  AddFile('Alpha', '');
  AssertEquals('', Pages);
end;

procedure TEpsPrefetchTests.OnlyFilesStillToBeNamed;
begin
  AddShow('ALPHA', 'Alpha', '');
  AddShow('BETA', 'Beta', '');
  AddShow('GAMMA', 'Gamma', '');
  AddFile('Alpha', '');
  AddFile('Beta', 'Beta S01E01 Pilot.mkv'); // already named
  AddFile('Gamma', '', fkCompanion); // not a video file: a subtitle row
  AssertEquals('', Pages);
  AddFile('Gamma', '');
  AssertEquals(BASE + 'Alpha/,' + BASE + 'Gamma/', Pages);
end;

procedure TEpsPrefetchTests.LookedUpTodayIsNot;
begin
  AddShow('ALPHA', 'Alpha', TODAY);
  AddShow('BETA', 'Beta', '');
  AddShow('GAMMA', 'Gamma', '20261208');
  AddFile('Alpha', '');
  AddFile('Beta', '');
  AddFile('Gamma', '');
  AssertEquals(BASE + 'Beta/,' + BASE + 'Gamma/', Pages);
end;

procedure TEpsPrefetchTests.ShowsFilterIsPutBack;
var
  Shows: TDbf;
begin
  AddShow('ALPHA', 'Alpha', '');
  AddShow('BETA', 'Beta', '');
  AddShow('BRAVO', 'Bravo', '');
  AddFile('Alpha', '');
  AddFile('Bravo', '');
  Shows := FTables[dbShows].aDB;
  // SHOWS filtered to the B shows.
  Shows.OnFilterRecord := @ShowsFilter;
  Shows.Filtered := True;
  FTables[dbShows].aRecCountDirty := False;
  // Alpha is found although the filter hides it.
  AssertEquals(BASE + 'Alpha/,' + BASE + 'Bravo/', Pages);
  AssertTrue('still filtered', Shows.Filtered);
  AssertTrue('same filter', Shows.OnFilterRecord = @ShowsFilter);
  Shows.First;
  AssertEquals('filter in force', 'Beta',
    Trim(Shows.FieldByName('DIRECTORY').AsString));
  AssertTrue('SHOWS record count to be counted again',
    FTables[dbShows].aRecCountDirty);
end;

procedure TEpsPrefetchTests.ClosingFetchesNothing;
begin
  AddShow('ALPHA', 'Alpha', '');
  AddShow('BETA', 'Beta', '');
  AddFile('Alpha', '');
  AddFile('Beta', '');
  FShuttingDown := True;
  AssertEquals('', Pages);
end;

procedure TEpsPrefetchTests.NothingTakenWhenNotStarted;
var
  s: String;
begin
  s := 'left over';
  AssertFalse(FPrefetch.Take(BASE + 'Alpha/', s));
  AssertEquals('', s);
  FPrefetch.Stop; // harmless with nothing started
end;

initialization
  RegisterTest(TEpsPrefetchTests);

end.
