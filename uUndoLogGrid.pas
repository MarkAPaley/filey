{ Filey - uUndoLogGrid.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uUndoLogGrid

   The Undo tab's grid of LOG.DBF: its UNDO column drawn as a checkbox,
   ticked by a click, Space or Enter, all ticked by Ctrl+A and all cleared
   by Ctrl+Z (Escape stops either part way), and the grid put into in-cell
   editing as the mouse or focus comes to it. After each change it says
   how many rows are ticked (OnUndoable), which is what the form's Undo
   button follows.

   These were TForm1 methods (the DBGridLog* handlers, DrawSimpleCheckBox,
   ToggleLogUndoBoxes, CheckLogCheckBoxes and the LocateRecordInBackground
   it used, with SaveDBGridState, RestoreDBGridState and
   GetGridForDataset). LOG.DBF and the grid stay the form's: TUndoLogGrid
   works on the table entry and grid it is given. The grid's mouse-move
   hint, right-click fonts and OnSelectEditor stay on the form too. Tested
   in tests/tcUndoLogGrid.pas.
============================================================================== }

unit uUndoLogGrid;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, db, dbf, DBGrids, Grids, Types, uDBF,
  uManagedUtils;

type
  PDBRecord = ^TDBRecord;

  // ACount: how many LOG.DBF rows have UNDO ticked.
  TUndoableEvent = procedure(ACount: Integer) of object;

  TUndoLogGrid = class
  private
  type
    // A grid's place and state, kept over a Locate that moves the record.
    TGridState = record
      BookMark: TBookmark;
      GridHasFocus: Boolean;
      IsEditing: Boolean;
      SelectedColumn: Integer;
      WasEnabled: Boolean;
    end;
  private
    FGrid: TDBGrid;
    FLog: PDBRecord;
    FOnUndoable: TUndoableEvent;
    FTicking: Boolean;
    FUI: TThrottledUI;
    procedure CellClick(Column: TColumn);
    procedure DblClick(Sender: TObject);
    procedure DrawCheckBox(const Rect: TRect; Checked: Boolean;
      Selected: Boolean);
    procedure DrawColumnCell(Sender: TObject; const Rect: TRect;
      DataCol: Integer; Column: TColumn; State: TGridDrawState);
    procedure EditInCell(Sender: TObject);
    // The grid showing LOG.DBF, or nil while it shows something else.
    function GridOnLog: TDBGrid;
    procedure KeyDown(Sender: TObject; var Key: word; Shift: TShiftState);
    function LocateInBackground(aDB: TDbf; const FieldName: String;
      const Value: variant; Options: TLocateOptions): Boolean;
    procedure MouseEnter(Sender: TObject);
    procedure MouseLeave(Sender: TObject);
    procedure RestoreGridState(aDB: TDbf; Grid: TDBGrid;
      const SavedState: TGridState);
    function SaveGridState(aDB: TDbf; Grid: TDBGrid): TGridState;
  public
    // ALog: the form's LOG.DBF entry, read on every call. AGrid: the grid
    // that shows it.
    constructor Create(AGrid: TDBGrid; ALog: PDBRecord);
    // Sets the grid's click, key, focus, mouse enter/leave and cell drawing
    // events to this object's.
    procedure Attach;
    // Some row of LOG.DBF has UNDO ticked. LOG.DBF keeps its record and the
    // grid its column, editing and focus. False while LOG.DBF isn't open.
    function AnyTicked: Boolean;
    // Tells OnUndoable how many rows are ticked, while LOG.DBF is open.
    procedure CheckUndoable;
    // How many rows, not counting deleted ones, have UNDO ticked. Read from
    // the file itself: LOG.DBF's record doesn't move, no event fires, and
    // changes not posted yet aren't seen. 0 while LOG.DBF isn't open.
    function TickedCount: Integer;
    // Ticks (or clears) UNDO on every row, from the first, until Escape.
    procedure TickAll(Value: Boolean);
    // TickAll is running. It posts every row, and calls CheckUndoable
    // itself at the end, so nothing need count the rows after each post.
    property IsTicking: Boolean read FTicking;
    property OnUndoable: TUndoableEvent read FOnUndoable write FOnUndoable;
  end;

implementation

uses
  Graphics, LCLIntf, LCLType, Math, uUtils;

constructor TUndoLogGrid.Create(AGrid: TDBGrid; ALog: PDBRecord);
begin
  inherited Create;
  FGrid := AGrid;
  FLog := ALog;
  FUI := TThrottledUI.Create(150);
end;

function TUndoLogGrid.AnyTicked: Boolean;
begin
  Result := Assigned(FLog^.aDB) and FLog^.aDB.Active and
    LocateInBackground(FLog^.aDB, 'UNDO', True, []);
end;

procedure TUndoLogGrid.Attach;
begin
  FGrid.OnCellClick := @CellClick;
  FGrid.OnColEnter := @EditInCell;
  FGrid.OnMouseEnter := @MouseEnter;
  FGrid.OnMouseLeave := @MouseLeave;
  FGrid.OnKeyDown := @KeyDown;
  FGrid.OnEnter := @EditInCell;
  FGrid.OnDblClick := @DblClick;
  FGrid.OnDrawColumnCell := @DrawColumnCell;
end;

procedure TUndoLogGrid.CellClick(Column: TColumn);
var
  Field: TField;
  db: TDbf;
  Grid: TDBGrid;
  Guard: TDataLayoutGuard;
begin
  if not (Assigned(Column) and Assigned(Column.Field) and
    Assigned(Column.Grid)) then Exit;
  Field := Column.Field;
  Grid := TDBGrid(Column.Grid);
  // Manual assignment instead of absolute
  db := TDbf(Field.DataSet);
  Guard := TDataLayoutGuard.Create(db, Grid, nil);
  if (Field.FieldName = 'UNDO') and (Field.DataType = ftBoolean) then
  begin
    db.Edit;
    Field.AsBoolean := not Field.AsBoolean;
    db.Post;
    Grid.InvalidateCol(Column.Index);
    CheckUndoable;
    Exit;
  end;
  // Any other column: edit it in the cell.
  if not (dgEditing in Grid.Options) then
    Grid.Options := Grid.Options + [dgEditing] - [dgRowSelect];
  Grid.EditorMode := True;
  CheckUndoable;
end;

procedure TUndoLogGrid.CheckUndoable;
var
  iCount: Integer = 0;
begin
  if not (Assigned(FLog^.aDB) and FLog^.aDB.Active) then Exit;
  if not Assigned(FOnUndoable) then Exit;
  // AnyTicked first: its Locate also ends an edit still open on a row.
  if AnyTicked then iCount := TickedCount;
  FOnUndoable(iCount);
end;

procedure TUndoLogGrid.DblClick(Sender: TObject);
begin
  // Remove row select and enable editing on double-click
  if dgRowSelect in FGrid.Options then
    FGrid.Options := FGrid.Options + [dgRowSelect, dgEditing,
      dgAlwaysShowEditor];
  FGrid.EditorMode := True;
end;

procedure TUndoLogGrid.DrawCheckBox(const Rect: TRect;
  Checked: Boolean; Selected: Boolean);
var
  c: TCanvas;
begin
  c := FGrid.Canvas;
  // Draw checkbox border
  c.Pen.Color := IfThen(Selected, clHighlightText, clGray);
  c.Pen.Style := psSolid;
  c.Brush.Style := bsClear;
  c.Rectangle(Rect);
  if not Checked then Exit;
  // Draw a simple checkmark if checked
  c.Pen.Color := IfThen(Selected, clHighlightText, clBlack);
  c.Pen.Width := 2;
  c.MoveTo(Rect.Left + 2, Rect.Top + 5);
  c.LineTo(Rect.Left + 5, Rect.Top + 8);
  c.LineTo(Rect.Left + 10, Rect.Top + 3);
  c.Pen.Width := 1;
end;

procedure TUndoLogGrid.DrawColumnCell(Sender: TObject;
  const Rect: TRect; DataCol: Integer; Column: TColumn; State: TGridDrawState);
var
  c: TCanvas;
  R: TRect;
  CSize: Integer;
  Flags: Integer;
begin
  // Standard guard: ensure we have data.
  if not (Assigned(Column) and Assigned(Column.Field)) then Exit;
  // Let the grid handle everything except the UNDO Boolean column.
  if (Column.Field.FieldName <> 'UNDO') or
    (Column.Field.DataType <> ftBoolean) then
  begin
    TDBGrid(Sender).DefaultDrawColumnCell(Rect, DataCol, Column, State);
    Exit;
  end;
  // Happy path: draw the UNDO Boolean as a checkbox.
  c := TDBGrid(Sender).Canvas;
  CSize := 13;
  // 1. Handle Colors
  if gdSelected in State then
  begin
    c.Brush.Color := clHighlight;
    c.Font.Color := clHighlightText;
  end
  else
  begin
    c.Brush.Color := clWindow;
    c.Font.Color := clWindowText;
  end;
  c.FillRect(Rect);
  // 2. Calculate Centering
  R.Left := Rect.Left + (Rect.Width - CSize) div 2;
  R.Top := Rect.Top + (Rect.Height - CSize) div 2;
  R.Width := CSize;
  R.Height := CSize;
  // 3. Set Flags
  Flags := DFCS_BUTTONCHECK;
  if Column.Field.AsBoolean then Flags := Flags or DFCS_CHECKED;
  if gdFocused in State then Flags := Flags or DFCS_PUSHED;
  // 4. Render
  {$IFDEF WINDOWS}
  DrawFrameControl(c.Handle, R, DFC_BUTTON, Flags);
  {$ELSE}
  DrawCheckBox(R, Column.Field.AsBoolean, gdSelected in State);
  {$ENDIF}
  // 5. Focus Rect
  if gdFocused in State then c.DrawFocusRect(Rect);
end;

// OnColEnter and OnEnter.
procedure TUndoLogGrid.EditInCell(Sender: TObject);
begin
  FGrid.Options := FGrid.Options + [dgRowSelect, dgEditing,
    dgAlwaysShowEditor];
  FGrid.EditorMode := True; // Force in-cell editing
end;

function TUndoLogGrid.GridOnLog: TDBGrid;
begin
  Result := nil;
  if Assigned(FLog^.aDB) and Assigned(FGrid.DataSource) and
    (FGrid.DataSource.DataSet = FLog^.aDB) then Result := FGrid;
end;

procedure TUndoLogGrid.KeyDown(Sender: TObject; var Key: word;
  Shift: TShiftState);
var
  col: TColumn;
  Grid: TDBGrid absolute Sender;
begin
  // 1. Identify the environment
  if not (Sender is TDBGrid) then Exit;
  // Find the dataset through the Grid's DataSource
  if (Grid.DataSource = nil) or (Grid.DataSource.DataSet = nil) then Exit;
  // 2. Global Shortcuts (Toggle All)
  if Shift = [ssCtrl] then
  begin
    case Key of
      Ord('A'): begin
        TickAll(True);
        Key := 0;
        Exit;
      end;
      Ord('Z'): begin
        TickAll(False);
        Key := 0;
        Exit;
      end;
    end;
  end;
  // 2. Early Exit if Grid is empty or index is invalid
  if (Grid.SelectedIndex < 0) or (Grid.Columns.Count = 0) then Exit;
  col := Grid.Columns[Grid.SelectedIndex];
  if not (Assigned(col) and Assigned(col.Field)) then Exit;
  // 3. Handle Boolean Toggle (Space/Enter)
  if (col.Field.FieldName = 'UNDO') and (col.Field.DataType = ftBoolean) then
  begin
    if (Key = VK_SPACE) or (Key = VK_RETURN) then
    begin
      if not (FLog^.aDB.State in [dsEdit, dsInsert]) then FLog^.aDB.Edit;
      col.Field.AsBoolean := not col.Field.AsBoolean;
      FLog^.aDB.Post;
      CheckUndoable;
      Key := 0;
      // Prevent the Grid from opening the text editor
      Exit;
    end;
  end;
  // 4. Standard Navigation / Editing
  case Key of
    VK_RETURN, VK_TAB, VK_F2: Grid.EditorMode := True;
    VK_ESCAPE: begin
      Grid.EditorMode := False;
      Key := 0;
    end;
  end;
end;

function TUndoLogGrid.LocateInBackground(aDB: TDbf; const FieldName: String;
  const Value: variant; Options: TLocateOptions): Boolean;
var
  SavedState: TGridState;
  Grid: TDBGrid;
  Guard: TDataLayoutGuard;
begin
  Result := False;
  Grid := GridOnLog;
  SavedState := SaveGridState(aDB, Grid);
  Guard := TDataLayoutGuard.Create(aDB);
  // DisableControls, auto-EnableControls
  if Assigned(Grid) then Grid.Enabled := False;
  try
    Result := aDB.Locate(FieldName, Value, Options);
  except
    on E: Exception do
    begin
      if IsProgrammingError(E) then raise;
      LogError('Error in LocateRecordInBackground', E);
      Result := False;
    end;
  end;
  RestoreGridState(aDB, Grid, SavedState);
end;

procedure TUndoLogGrid.MouseEnter(Sender: TObject);
var
  // No memory is allocated for 'Grid'; it just looks at 'Sender'
  Grid: TDBGrid absolute Sender;
  DS: TDataSet; // Same as TDbf
  // Don't use a TDataLayoutGuard here, to see Ctrl-A in action
begin
  if not (Sender is TDBGrid) then Exit;
  // The "Chain of Command" check
  if (Grid.DataSource = nil) or (Grid.DataSource.DataSet = nil) then Exit;
  DS := Grid.DataSource.DataSet;
  if not DS.Active then Exit;
  if Grid.Focused and Grid.EditorMode then Exit;

  if not (DS.State in [dsEdit, dsInsert]) then
  begin
    if (DS is TDbf) and IsPhysicallyReadOnly(TDbf(DS)) then Exit;
    try
      DS.Edit;
    except
      // Someone else holds this record: the LOCKED badge is already
      // showing, and a mouse-over shouldn't pop an error dialog.
      on EDbfRecordLocked do Exit;
    end;
  end;

  SafeSetFocus(Grid);
  CheckUndoable;
  Grid.Options := Grid.Options + [dgRowSelect, dgEditing,
    dgAlwaysShowEditor, dgCellHints] - [dgAlwaysShowSelection];
  // Final step: trigger the editor
  Grid.EditorMode := True;
end;

procedure TUndoLogGrid.MouseLeave(Sender: TObject);
var
  Grid: TDBGrid absolute Sender;
begin
  // 1. Identify the Grid
  if not (Sender is TDBGrid) then Exit;
  // 2. Identify the Data
  if (Grid.DataSource = nil) or (Grid.DataSource.DataSet = nil) then Exit;
  // 3. Refresh the UI State
  CheckUndoable;
  // Note: We are deliberately NOT changing Grid.Options or EditorMode
  // here to let the user keep typing even if the mouse slips off the grid
end;

procedure TUndoLogGrid.RestoreGridState(aDB: TDbf; Grid: TDBGrid;
  const SavedState: TGridState);
begin
  try
    // Restore dataset position first
    if aDB.Active and (SavedState.BookMark <> Default(TBookmark)) then
    begin
      try
        aDB.GotoBookmark(SavedState.BookMark);
      except //{ If bookmark is invalid (record deleted, etc.), go to nearest position
        try
          aDB.First; // Fallback to first record
        except // Dataset might be empty now
        end;
      end;
    end;
    // No EnableControls: LocateInBackground's guard does that, and a second
    // one would cancel the caller's own DisableControls.
    // Restore grid state
    if Assigned(Grid) then
    begin
      Grid.Enabled := SavedState.WasEnabled;
      // Restore selected column
      if (SavedState.SelectedColumn >= 0) and
        (SavedState.SelectedColumn < Grid.Columns.Count) then
        Grid.SelectedIndex := SavedState.SelectedColumn;
      // Restore editing mode
      if SavedState.IsEditing then Grid.EditorMode := True;
      // Restore focus
      if SavedState.GridHasFocus and Grid.CanFocus then SafeSetFocus(Grid);
    end;
  except
    on E: Exception do
    begin
      if IsProgrammingError(E) then raise;
      LogError('Error restoring DBGrid state', E);
    end;
  end;
end;

function TUndoLogGrid.SaveGridState(aDB: TDbf; Grid: TDBGrid): TGridState;
begin
  Result.BookMark := Default(TBookmark);
  Result.SelectedColumn := -1;
  Result.IsEditing := False;
  Result.WasEnabled := True;
  Result.GridHasFocus := False;
  // Save dataset position
  if aDB.Active and (aDB.RecordCount > 0) then
  begin
    try
      Result.BookMark := aDB.GetBookmark;
    except
      Result.BookMark := Default(TBookmark);
      // Handle invalid bookmark
    end;
  end;
  // Save grid state
  if not Assigned(Grid) then Exit;
  Result.SelectedColumn := Grid.SelectedIndex;
  Result.IsEditing := Grid.EditorMode;
  Result.WasEnabled := Grid.Enabled;
  Result.GridHasFocus := Grid.Focused;
end;

procedure TUndoLogGrid.TickAll(Value: Boolean);
var
  Guard: TDataLayoutGuard;
  db: TDbf;
begin
  db := FLog^.aDB;
  Guard := TDataLayoutGuard.Create(db, FGrid, nil);
  FTicking := True;
  try
    db.First;
    while not db.EOF do
    begin
      // Check if Escape is pressed
      if (GetKeyState(VK_ESCAPE) < 0) then Break; // Exit the loop early
      db.Edit;
      db.FieldByName('UNDO').AsBoolean := Value;
      db.Post;
      db.Next;
      FUI.Check; // Allow the OS to process the Escape key press
    end;
  finally
    FTicking := False;
    CheckUndoable;
  end;
end;

function TUndoLogGrid.TickedCount: Integer;
var
  Buf: array of ansichar = nil;
  db: TDbf;
  i, iUndo: Integer;
begin
  Result := 0;
  db := FLog^.aDB;
  if not (Assigned(db) and db.Active) then Exit;
  iUndo := -1;
  for i := 0 to db.DbfFile.FieldDefs.Count - 1 do
    if SameText(db.DbfFile.FieldDefs.Items[i].FieldName, 'UNDO') then
      iUndo := db.DbfFile.FieldDefs.Items[i].Offset;
  if iUndo < 0 then Exit;
  SetLength(Buf, db.DbfFile.RecordSize + 1);
  for i := 1 to db.DbfFile.RecordCount do
  begin
    if db.DbfFile.ReadRecord(i, @Buf[0]) = 0 then Break;
    // The first byte is '*' in a deleted record.
    if (Buf[0] <> '*') and (Buf[iUndo] in ['T', 't']) then Inc(Result);
  end;
end;

end.
