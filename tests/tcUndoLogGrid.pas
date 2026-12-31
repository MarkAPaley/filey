{ Filey - tcUndoLogGrid.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

unit tcUndoLogGrid;

{ Tests for the Undo tab's LOG.DBF grid (uUndoLogGrid.TUndoLogGrid), on a
  real LOG.DBF-shaped table in a temporary folder, shown in a grid that is
  never put on screen: whether any row is ticked, and that asking leaves
  the table on the record it was on; ticking and clearing every row; what
  the Undo button is told, and that it is told nothing while LOG.DBF
  isn't open. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, DBGrids, fpcunit, testregistry, uDBF, uUndoLogGrid;

type
  TUndoLogGridTests = class(TTestCase)
  private
    FDir: String;
    FGrid: TDBGrid;
    FLog: TDBRecord;
    FReports: TStringList;
    FSource: TDataSource;
    FUndoLog: TUndoLogGrid;
    procedure AddRow(const AFrom: String; AUndo: Boolean);
    function TickedCount: Integer;
    procedure Undoable(ACount: Integer);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure NothingTickedIsNotUndoable;
    procedure OneTickedIsUndoable;
    procedure AskingKeepsTheRecord;
    procedure AskingKeepsControlsDisabled;
    procedure TickAllThenClearAll;
    procedure CountsTheTickedRows;
    procedure ClosedTableTellsNothing;
    procedure AttachSetsTheGridEvents;
  end;

implementation

uses
  FileUtil;

procedure TUndoLogGridTests.SetUp;
var
  Tbl: TAccessDbf;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-undologgrid-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(FDir);
  Tbl := TAccessDbf.Create(nil);
  Tbl.FilePathFull := FDir;
  Tbl.TableName := 'log.dbf';
  Tbl.TableLevel := 4;
  Tbl.FieldDefs.Add('FROMPATH', ftString, 60);
  Tbl.FieldDefs.Add('UNDO', ftBoolean);
  Tbl.CreateTable;
  Tbl.Open;
  FLog := Default(TDBRecord);
  FLog.aDB := Tbl;
  FSource := TDataSource.Create(nil);
  FSource.DataSet := Tbl;
  FGrid := TDBGrid.Create(nil);
  FGrid.DataSource := FSource;
  FReports := TStringList.Create;
  FUndoLog := TUndoLogGrid.Create(FGrid, @FLog);
  FUndoLog.OnUndoable := @Undoable;
end;

procedure TUndoLogGridTests.TearDown;
begin
  FUndoLog.Free;
  FGrid.Free;
  FSource.Free;
  FLog.aDB.Free;
  FReports.Free;
  DeleteDirectory(FDir, False);
end;

procedure TUndoLogGridTests.AddRow(const AFrom: String; AUndo: Boolean);
begin
  FLog.aDB.Append;
  FLog.aDB.FieldByName('FROMPATH').AsString := AFrom;
  FLog.aDB.FieldByName('UNDO').AsBoolean := AUndo;
  FLog.aDB.Post;
end;

function TUndoLogGridTests.TickedCount: Integer;
begin
  Result := 0;
  FLog.aDB.First;
  while not FLog.aDB.EOF do
  begin
    if FLog.aDB.FieldByName('UNDO').AsBoolean then Inc(Result);
    FLog.aDB.Next;
  end;
end;

procedure TUndoLogGridTests.Undoable(ACount: Integer);
begin
  FReports.Add(IntToStr(ACount));
end;

procedure TUndoLogGridTests.NothingTickedIsNotUndoable;
begin
  AssertFalse('empty', FUndoLog.AnyTicked);
  AddRow('a.mkv', False);
  AddRow('b.mkv', False);
  AssertFalse('none ticked', FUndoLog.AnyTicked);
  FUndoLog.CheckUndoable;
  AssertEquals('0', FReports.CommaText);
end;

procedure TUndoLogGridTests.OneTickedIsUndoable;
begin
  AddRow('a.mkv', False);
  AddRow('b.mkv', True);
  AddRow('c.mkv', False);
  AssertTrue(FUndoLog.AnyTicked);
  FUndoLog.CheckUndoable;
  AssertEquals('1', FReports.CommaText);
end;

procedure TUndoLogGridTests.AskingKeepsTheRecord;
begin
  AddRow('a.mkv', False);
  AddRow('b.mkv', False);
  AddRow('c.mkv', True);
  FLog.aDB.First;
  AssertTrue(FUndoLog.AnyTicked);
  AssertEquals('a.mkv', FLog.aDB.FieldByName('FROMPATH').AsString);
  AssertTrue('controls enabled again', not FLog.aDB.ControlsDisabled);
end;

// The caller's own DisableControls (tsLogShow's guard) has to survive.
procedure TUndoLogGridTests.AskingKeepsControlsDisabled;
begin
  AddRow('a.mkv', True);
  FLog.aDB.DisableControls;
  try
    AssertTrue(FUndoLog.AnyTicked);
    AssertTrue('still disabled', FLog.aDB.ControlsDisabled);
  finally
    FLog.aDB.EnableControls;
  end;
  AssertFalse('enabled again', FLog.aDB.ControlsDisabled);
end;

procedure TUndoLogGridTests.TickAllThenClearAll;
begin
  AddRow('a.mkv', False);
  AddRow('b.mkv', True);
  AddRow('c.mkv', False);
  FUndoLog.TickAll(True);
  AssertEquals('all ticked', 3, TickedCount);
  FUndoLog.TickAll(False);
  AssertEquals('all cleared', 0, TickedCount);
  AssertEquals('told once each time', '3,0', FReports.CommaText);
end;

// Deleted rows are left out, ticks just posted are in, and LOG.DBF stays on
// its record.
procedure TUndoLogGridTests.CountsTheTickedRows;
var
  i: Integer;
begin
  AssertEquals('empty', 0, FUndoLog.TickedCount);
  for i := 1 to 300 do AddRow(IntToStr(i), i mod 3 = 0);
  AssertEquals('100 of 300', 100, FUndoLog.TickedCount);
  AssertEquals('on the last row', '300',
    FLog.aDB.FieldByName('FROMPATH').AsString);
  FLog.aDB.Delete;
  AssertEquals('one deleted', 99, FUndoLog.TickedCount);
  FLog.aDB.First;
  FLog.aDB.Edit;
  FLog.aDB.FieldByName('UNDO').AsBoolean := True;
  FLog.aDB.Post;
  AssertEquals('one more ticked', 100, FUndoLog.TickedCount);
  AssertEquals('on the first row', '1',
    FLog.aDB.FieldByName('FROMPATH').AsString);
  AssertEquals('same as walking it', TickedCount, FUndoLog.TickedCount);
end;

procedure TUndoLogGridTests.ClosedTableTellsNothing;
begin
  AddRow('a.mkv', True);
  FLog.aDB.Close;
  AssertFalse(FUndoLog.AnyTicked);
  AssertEquals(0, FUndoLog.TickedCount);
  FUndoLog.CheckUndoable;
  AssertEquals('', FReports.CommaText);
end;

procedure TUndoLogGridTests.AttachSetsTheGridEvents;
begin
  AssertFalse('before', Assigned(FGrid.OnCellClick));
  FUndoLog.Attach;
  AssertTrue('OnCellClick', Assigned(FGrid.OnCellClick));
  AssertTrue('OnColEnter', Assigned(FGrid.OnColEnter));
  AssertTrue('OnDblClick', Assigned(FGrid.OnDblClick));
  AssertTrue('OnDrawColumnCell', Assigned(FGrid.OnDrawColumnCell));
  AssertTrue('OnEnter', Assigned(FGrid.OnEnter));
  AssertTrue('OnKeyDown', Assigned(FGrid.OnKeyDown));
  AssertTrue('OnMouseEnter', Assigned(FGrid.OnMouseEnter));
  AssertTrue('OnMouseLeave', Assigned(FGrid.OnMouseLeave));
end;

initialization
  RegisterTest(TUndoLogGridTests);
end.
