{ Filey - tcTableFields.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcTableFields;

{ Reading and writing the current record's fields (uTableFields.
  TTableFields), on real LIST.DBF- and LOG.DBF-shaped tables in a temporary
  folder: what is trimmed and decoded, what is left alone while the
  program shuts down or a table isn't open, and what read-only media
  stops. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, fpcunit, testregistry, uDBF, uTableFields;

type
  TTableFieldsTests = class(TTestCase)
  private
    FDir: String;
    FFields: TTableFields;
    FMessages: TStringList;
    FShuttingDown: Boolean;
    FTables: TDBFArray;
    function NewTable(const AName: String; AFieldDefs: TFieldDefs): TAccessDbf;
    procedure ReadOnly(const AMessage: String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ReadsTrimmedValue;
    procedure EmptyOrUnopenedGivesNothing;
    procedure ShuttingDownLeavesTablesAlone;
    procedure WriteDecodesEntities;
    procedure PathWrittenOnlyWhileBlank;
    procedure ReadOnlyMediaIsReportedNotWritten;
    procedure LogUndoIsSet;
    procedure FileKindIsStored;
  end;

implementation

uses
  FileUtil, uStrings;

procedure TTableFieldsTests.SetUp;
var
  Defs: TFieldDefs;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-tablefields-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(FDir);
  FTables := Default(TDBFArray);
  FShuttingDown := False;
  FMessages := TStringList.Create;
  Defs := TFieldDefs.Create(nil);
  try
    Defs.Add('TITLE', ftString, 40);
    Defs.Add('FROMPATH', ftString, 60);
    Defs.Add('TREELEVEL', ftString, 1);
    FTables[dbList].aDB := NewTable('list.dbf', Defs);
    Defs.Clear;
    Defs.Add('UNDO', ftBoolean);
    FTables[dbLog].aDB := NewTable('log.dbf', Defs);
  finally
    Defs.Free;
  end;
  FTables[dbList].aIsInitialized := True;
  FTables[dbLog].aIsInitialized := True;
  FFields := TTableFields.Create(@FTables, @FShuttingDown);
  FFields.OnReadOnly := @ReadOnly;
end;

procedure TTableFieldsTests.TearDown;
begin
  FFields.Free;
  FTables[dbList].aDB.Free;
  FTables[dbLog].aDB.Free;
  FMessages.Free;
  DeleteDirectory(FDir, False);
end;

function TTableFieldsTests.NewTable(const AName: String;
  AFieldDefs: TFieldDefs): TAccessDbf;
begin
  Result := TAccessDbf.Create(nil);
  Result.FilePathFull := FDir;
  Result.TableName := AName;
  Result.TableLevel := 4;
  Result.FieldDefs.Assign(AFieldDefs);
  Result.CreateTable;
  Result.Open;
end;

procedure TTableFieldsTests.ReadOnly(const AMessage: String);
begin
  FMessages.Add(AMessage);
end;

procedure TTableFieldsTests.ReadsTrimmedValue;
var
  List: TAccessDbf;
begin
  List := TAccessDbf(FTables[dbList].aDB);
  List.Append;
  List.FieldByName('TITLE').AsString := '  The Show ';
  List.Post;
  AssertEquals('The Show', FFields.ListTitle);
  AssertEquals('The Show', FFields.GetValue(dbList, 'TITLE'));
end;

procedure TTableFieldsTests.EmptyOrUnopenedGivesNothing;
begin
  AssertEquals('empty table', '', FFields.ListTitle);
  FTables[dbList].aDB.Append;
  FTables[dbList].aDB.FieldByName('TITLE').AsString := 'Show';
  FTables[dbList].aDB.Post;
  FTables[dbList].aIsInitialized := False;
  AssertEquals('not initialized', '', FFields.ListTitle);
  FFields.ListTitle := 'Other';
  FTables[dbList].aIsInitialized := True;
  AssertEquals('not written', 'Show', FFields.ListTitle);
  FTables[dbList].aDB.Close;
  AssertEquals('closed', '', FFields.ListTitle);
end;

procedure TTableFieldsTests.ShuttingDownLeavesTablesAlone;
begin
  FTables[dbList].aDB.Append;
  FTables[dbList].aDB.FieldByName('TITLE').AsString := 'Show';
  FTables[dbList].aDB.Post;
  FShuttingDown := True;
  AssertEquals('nothing read', '', FFields.ListTitle);
  FFields.ListTitle := 'Other';
  FShuttingDown := False;
  AssertEquals('nothing written', 'Show', FFields.ListTitle);
end;

procedure TTableFieldsTests.WriteDecodesEntities;
begin
  FTables[dbList].aDB.Append;
  FTables[dbList].aDB.Post;
  FFields.ListTitle := 'Tom &amp; Jerry';
  AssertEquals('Tom & Jerry', FFields.ListTitle);
  AssertEquals('posted', Ord(dsBrowse), Ord(FTables[dbList].aDB.State));
end;

procedure TTableFieldsTests.PathWrittenOnlyWhileBlank;
begin
  FTables[dbList].aDB.Append;
  FTables[dbList].aDB.Post;
  FFields.ListFromPath := '/first';
  FFields.ListFromPath := '/second';
  AssertEquals('/first', FFields.ListFromPath);
  // An ordinary field is simply replaced.
  FFields.ListTitle := 'One';
  FFields.ListTitle := 'Two';
  AssertEquals('Two', FFields.ListTitle);
end;

procedure TTableFieldsTests.ReadOnlyMediaIsReportedNotWritten;
var
  List: TAccessDbf;
begin
  List := TAccessDbf(FTables[dbList].aDB);
  List.Append;
  List.FieldByName('TITLE').AsString := 'Show';
  List.Post;
  List.MarkPhysicalReadOnly('the test says so');
  FFields.ListTitle := 'Other';
  AssertEquals('not written', 'Show', FFields.ListTitle);
  AssertEquals('one message', 1, FMessages.Count);
  AssertTrue('tagged', Pos(rsStatusReadOnly, FMessages[0]) > 0);
  AssertTrue('names the field', Pos('TITLE', FMessages[0]) > 0);
  AssertTrue('gives the reason', Pos('the test says so', FMessages[0]) > 0);
end;

procedure TTableFieldsTests.LogUndoIsSet;
var
  Log: TAccessDbf;
begin
  Log := TAccessDbf(FTables[dbLog].aDB);
  Log.Append;
  Log.FieldByName('UNDO').AsBoolean := False;
  Log.Post;
  FFields.SetLogUndo(True);
  AssertTrue(Log.FieldByName('UNDO').AsBoolean);
  FFields.SetLogUndo(False);
  AssertFalse(Log.FieldByName('UNDO').AsBoolean);
end;

procedure TTableFieldsTests.FileKindIsStored;
var
  Kind: TFileKind;
begin
  FTables[dbList].aDB.Append;
  FTables[dbList].aDB.Post;
  AssertTrue('blank', FFields.ListFileKind = fkOther);
  for Kind in TFileKind do
  begin
    FFields.ListFileKind := Kind;
    AssertTrue(FFields.ListFileKind = Kind);
    AssertEquals(FILE_KIND_CODES[Kind], FFields.GetValue(dbList,
      'TREELEVEL'));
  end;
end;

initialization
  RegisterTest(TTableFieldsTests);
end.
