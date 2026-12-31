{ Filey - tcEpisodeImport.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

unit tcEpisodeImport;

{ Tests for bringing a show's episodes in (uEpisodeImport.TEpisodeImport),
  on real TEMPEPS.DBF- and EPS.DBF-shaped tables (uDBF.SetupSchemaEps) in a
  temporary folder: the scraped rows written to TEMPEPS.DBF with their
  episode numbers made S01E01-style and what the memo is given; Clear
  emptying it; and the copy into EPS.DBF - only episodes it hasn't got,
  case ignored, entities decoded, EPNUM's spaces and dots taken out,
  SORTORDER made, and a row with no title given the fallback. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, dbf, fpcunit, testregistry, uDBF, uEpGuideScraping,
  uEpisodeImport, uEpisodeMatching, uTableFields;

type
  TEpisodeImportTests = class(TTestCase)
  private
    FDir: String;
    FFields: TTableFields;
    FImport: TEpisodeImport;
    FLines: TStringList;
    FMatcher: TEpisodeMatcher;
    FShuttingDown: Boolean;
    FTables: TDBFArray;
    FTicks: Integer;
    procedure AddEps(ADbType: TDbType; const ATitle, AEpNum, AEpName: String);
    function Eps(const AEpNum: String; const AField: String): String;
    procedure Line(const ALine: String);
    function NewTable(const AName: String; AIndexed: Boolean): TAccessDbf;
    function Rows(const APairs: array of String): TEpGuideRows;
    procedure Tick;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AddRowsWritesTempEps;
    procedure AddRowsTellsTheMemoWhatWasStored;
    procedure ClearEmptiesTempEps;
    procedure CopyNewSkipsEpisodesAlreadyThere;
    procedure CopyNewTwiceAddsNothing;
    procedure CopyNewSeesPastAFilter;
    procedure CopyNewKeepsSortOrder;
    procedure CopyNewDecodesAndTidies;
    procedure CopyNewGivesUntitledRowsTheFallback;
  end;

implementation

uses
  FileUtil;

procedure TEpisodeImportTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-episodeimport-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(FDir);
  FTables := Default(TDBFArray);
  FShuttingDown := False;
  FTables[dbTempEps].aDB := NewTable('tempeps.dbf', False);
  FTables[dbEps].aDB := NewTable('eps.dbf', True);
  FTables[dbTempEps].aIsInitialized := True;
  FTables[dbEps].aIsInitialized := True;
  FFields := TTableFields.Create(@FTables, @FShuttingDown);
  FMatcher := TEpisodeMatcher.Create;
  FLines := TStringList.Create;
  FTicks := 0;
  FImport := TEpisodeImport.Create(@FTables, FFields, FMatcher);
  FImport.OnLine := @Line;
  FImport.OnTick := @Tick;
end;

procedure TEpisodeImportTests.TearDown;
begin
  FImport.Free;
  FLines.Free;
  FMatcher.Free;
  FFields.Free;
  FTables[dbTempEps].aDB.Free;
  FTables[dbEps].aDB.Free;
  DeleteDirectory(FDir, False);
end;

function TEpisodeImportTests.NewTable(const AName: String;
  AIndexed: Boolean): TAccessDbf;
begin
  Result := TAccessDbf.Create(nil);
  Result.FilePathFull := FDir;
  Result.TableName := AName;
  Result.TableLevel := 4;
  SetupSchemaEps(Result);
  Result.CreateTable;
  if AIndexed then
  begin
    Result.Exclusive := True;
    Result.Open;
    Result.AddIndex('SORTORDER', 'SORTORDER', []);
    Result.Close;
    Result.Exclusive := False;
  end;
  Result.Open;
end;

procedure TEpisodeImportTests.AddEps(ADbType: TDbType;
  const ATitle, AEpNum, AEpName: String);
var
  Tbl: TDbf;
begin
  Tbl := FTables[ADbType].aDB;
  Tbl.Append;
  Tbl.FieldByName('TITLE').AsString := ATitle;
  Tbl.FieldByName('EPNUM').AsString := AEpNum;
  Tbl.FieldByName('EPNAME').AsString := AEpName;
  Tbl.Post;
end;

// AField of the EPS.DBF row with AEpNum; '' when there is none.
function TEpisodeImportTests.Eps(const AEpNum: String;
  const AField: String): String;
begin
  Result := '';
  if FTables[dbEps].aDB.Locate('EPNUM', AEpNum, []) then
    Result := Trim(FTables[dbEps].aDB.FieldByName(AField).AsString);
end;

procedure TEpisodeImportTests.Line(const ALine: String);
begin
  FLines.Add(ALine);
end;

// Pairs of episode number and name.
function TEpisodeImportTests.Rows(const APairs: array of String): TEpGuideRows;
var
  i: Integer;
begin
  Result := nil;
  SetLength(Result, Length(APairs) div 2);
  for i := 0 to High(Result) do
  begin
    Result[i].EpNum := APairs[2 * i];
    Result[i].EpName := APairs[2 * i + 1];
  end;
end;

procedure TEpisodeImportTests.Tick;
begin
  Inc(FTicks);
end;

procedure TEpisodeImportTests.AddRowsWritesTempEps;
var
  TempEps: TDbf;
begin
  FImport.Clear;
  FImport.AddRows('The Show', Rows(['1-1', 'Pilot', '1x02', 'Second']));
  TempEps := FTables[dbTempEps].aDB;
  TempEps.First; // cancels the appended, unposted record, as CopyNew's does
  AssertEquals('rows', 2, TempEps.RecordCount);
  AssertEquals('The Show', Trim(TempEps.FieldByName('TITLE').AsString));
  AssertEquals('S01E01', Trim(TempEps.FieldByName('EPNUM').AsString));
  AssertEquals('Pilot', Trim(TempEps.FieldByName('EPNAME').AsString));
  TempEps.Next;
  AssertEquals('S01E02', Trim(TempEps.FieldByName('EPNUM').AsString));
  AssertEquals('ticks', 2, FTicks);
end;

procedure TEpisodeImportTests.AddRowsTellsTheMemoWhatWasStored;
var
  Long: String;
begin
  Long := StringOfChar('x', LEN_TITLE + 20);
  FImport.Clear;
  FImport.AddRows('The Show', Rows(['1-1', 'Fish &amp; Chips', '1-2', Long]));
  AssertEquals(2, FLines.Count);
  AssertEquals('entities decoded', ' S01E01 Fish & Chips', FLines[0]);
  AssertEquals('cut to the field', ' S01E02 ' + StringOfChar('x', LEN_TITLE),
    FLines[1]);
end;

procedure TEpisodeImportTests.ClearEmptiesTempEps;
begin
  AddEps(dbTempEps, 'Old Show', 'S09E09', 'Old');
  FImport.Clear;
  FTables[dbTempEps].aDB.First;
  AssertEquals(0, FTables[dbTempEps].aDB.RecordCount);
  AssertTrue('count marked stale', FTables[dbTempEps].aRecCountDirty);
end;

procedure TEpisodeImportTests.CopyNewSkipsEpisodesAlreadyThere;
begin
  AddEps(dbEps, 'The Show', 'S01E01', 'Pilot');
  AddEps(dbTempEps, 'the show', 'S01E01', 'Pilot (again)');
  AddEps(dbTempEps, 'The Show', 'S01E02', 'Second');
  AssertEquals('added', 1, FImport.CopyNew('Fallback'));
  AssertEquals('rows', 2, FTables[dbEps].aDB.RecordCount);
  AssertEquals('kept', 'Pilot', Eps('S01E01', 'EPNAME'));
  AssertEquals('Second', Eps('S01E02', 'EPNAME'));
  AssertEquals('sort order', 'TheShowS01E02Second',
    Eps('S01E02', 'SORTORDER'));
  AssertEquals('index put back', '', FTables[dbEps].aDB.IndexName);
end;

procedure TEpisodeImportTests.CopyNewTwiceAddsNothing;
begin
  // Entities used to make a title or number look new every time.
  AddEps(dbTempEps, 'Law &amp; Order', 'S01 E0.3', 'Fish');
  AddEps(dbTempEps, 'Law &amp; Order', 'S01E03', 'Listed twice');
  AssertEquals('first', 1, FImport.CopyNew('Fallback'));
  AssertEquals('again', 0, FImport.CopyNew('Fallback'));
  AssertEquals('rows', 1, FTables[dbEps].aDB.RecordCount);
end;

procedure TEpisodeImportTests.CopyNewSeesPastAFilter;
begin
  AddEps(dbEps, 'The Show', 'S01E01', 'Pilot');
  AddEps(dbTempEps, 'The Show', 'S01E01', 'Pilot');
  FTables[dbEps].aDB.Filter := 'TITLE = "Another Show"';
  FTables[dbEps].aDB.Filtered := True;
  AssertEquals('added', 0, FImport.CopyNew('Fallback'));
  AssertTrue('filter put back', FTables[dbEps].aDB.Filtered);
end;

procedure TEpisodeImportTests.CopyNewKeepsSortOrder;
var
  sGot: String;
begin
  AddEps(dbTempEps, 'The Show', 'S01E03', '');
  AddEps(dbTempEps, 'The Show', 'S01E01', '');
  AddEps(dbTempEps, 'The Show', 'S01E02', '');
  AssertEquals(3, FImport.CopyNew('Fallback'));
  FTables[dbEps].aDB.IndexName := 'SORTORDER';
  FTables[dbEps].aDB.First;
  sGot := '';
  while not FTables[dbEps].aDB.EOF do
  begin
    sGot := sGot + Trim(FTables[dbEps].aDB.FieldByName('EPNUM').AsString) +
      ' ';
    FTables[dbEps].aDB.Next;
  end;
  AssertEquals('S01E01 S01E02 S01E03 ', sGot);
end;

procedure TEpisodeImportTests.CopyNewDecodesAndTidies;
begin
  AddEps(dbTempEps, 'Law &amp; Order', 'S01 E0.3', 'Fish &amp; Chips');
  AssertEquals(1, FImport.CopyNew('Fallback'));
  AssertEquals('Law & Order', Eps('S01E03', 'TITLE'));
  AssertEquals('Fish & Chips', Eps('S01E03', 'EPNAME'));
end;

procedure TEpisodeImportTests.CopyNewGivesUntitledRowsTheFallback;
begin
  AddEps(dbTempEps, '', 'S02E01', 'Untitled');
  AssertEquals(1, FImport.CopyNew('The Show'));
  AssertEquals('The Show', Eps('S02E01', 'TITLE'));
  FTables[dbTempEps].aDB.First;
  AssertEquals('in TEMPEPS too', 'The Show',
    Trim(FTables[dbTempEps].aDB.FieldByName('TITLE').AsString));
end;

initialization
  RegisterTest(TEpisodeImportTests);
end.
