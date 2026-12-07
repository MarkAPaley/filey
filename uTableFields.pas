{ Filey - uTableFields.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uTableFields

   Reading and writing one field of the current record of the form's
   tables: GetValue and SetValue for any table and field, and a property
   for each LIST.DBF, EPS.DBF and SHOWS.DBF field the form uses by name
   (Fields.ListTitle, Fields.ShowsDirectory, ...).

   TForm1 used to do this itself, with a Get or Set method per field
   (GetListTitle, SetListEpNum, ...) over SafeGetDbField and SetDbField.
   The tables, and whether the program is shutting down, are still the
   form's: TTableFields reads them where they lie. A write to a table on
   read-only media is not made, and is reported through OnReadOnly (the
   form shows it in the status bar). Tested in tests/tcTableFields.pas.
============================================================================== }

unit uTableFields;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uDBF;

type
  PDBFArray = ^TDBFArray;

  TTableMessageEvent = procedure(const AMessage: String) of object;

  // Field access to the current record of each of the form's tables.
  TTableFields = class
  private
    FOnReadOnly: TTableMessageEvent;
    FShuttingDown: PBoolean;
    FTables: PDBFArray;
    function CanUse(ADbType: TDbType): Boolean;
    function GetEps(AIndex: Integer): String;
    function GetList(AIndex: Integer): String;
    function GetShows(AIndex: Integer): String;
    procedure SetList(AIndex: Integer; const AValue: String);
    procedure SetListIfBlank(AIndex: Integer; const AValue: String);
    procedure Store(ADbType: TDbType; const AField, AValue: String);
  public
    // ATables and AShuttingDown are the form's, read on every call. While
    // AShuttingDown^ is True, or a table isn't initialized yet, nothing is
    // read (GetValue gives '') or written.
    constructor Create(ATables: PDBFArray; AShuttingDown: PBoolean);
    // AField of ADbType's current record, trimmed; '' if the table is
    // closed or empty. A read error is logged and gives ''.
    function GetValue(ADbType: TDbType; const AField: String): String;
    // Sets AField of ADbType's current record to AValue, with any HTML
    // entities (&amp; ...) in it decoded, and posts it. On read-only
    // media nothing is written and OnReadOnly is told why. A failed write
    // raises EFileyDatabaseException.
    procedure SetValue(ADbType: TDbType; const AField, AValue: String);
    // LOG.DBF's UNDO box on its current record.
    procedure SetLogUndo(AValue: Boolean);

    property EpsEpName: String index 0 read GetEps;
    property EpsSortOrder: String index 1 read GetEps;
    property EpsTitle: String index 2 read GetEps;

    property ListDirectory: String index 0 read GetList write SetList;
    property ListEpName: String index 1 read GetList write SetList;
    property ListEpNum: String index 2 read GetList write SetList;
    property ListExt: String index 3 read GetList write SetList;
    property ListFrom: String index 4 read GetList write SetList;
    property ListNameNPath: String index 5 read GetList write SetList;
    property ListTitle: String index 6 read GetList write SetList;
    property ListTo: String index 7 read GetList write SetList;
    property ListTreeLevel: String index 8 read GetList write SetList;
    // Written only while blank: the first path a file is given stays.
    property ListFromPath: String index 9 read GetList write SetListIfBlank;
    property ListToPath: String index 10 read GetList write SetListIfBlank;

    property ShowsDirectory: String index 0 read GetShows;
    property ShowsLookUpDate: String index 1 read GetShows;
    property ShowsTitle: String index 2 read GetShows;

    property OnReadOnly: TTableMessageEvent read FOnReadOnly write FOnReadOnly;
  end;

implementation

uses
  Dbf, TypInfo, uManagedUtils, uStrings, uUtils;

const
  EPS_FIELDS: array[0..2] of String = ('EPNAME', 'SORTORDER', 'TITLE');
  LIST_FIELDS: array[0..10] of String = ('DIRECTORY', 'EPNAME', 'EPNUM',
    'EXTENSION', 'FROM', 'NAMENPATH', 'TITLE', 'TO', 'TREELEVEL',
    'FROMPATH', 'TOPATH');
  SHOWS_FIELDS: array[0..2] of String = ('DIRECTORY', 'LOOKUPDATE', 'TITLE');

constructor TTableFields.Create(ATables: PDBFArray; AShuttingDown: PBoolean);
begin
  inherited Create;
  FTables := ATables;
  FShuttingDown := AShuttingDown;
end;

function TTableFields.CanUse(ADbType: TDbType): Boolean;
begin
  Result := not FShuttingDown^ and FTables^[ADbType].aIsInitialized;
end;

function TTableFields.GetValue(ADbType: TDbType; const AField: String): String;
var
  db: TDbf;
begin
  Result := '';
  db := FTables^[ADbType].aDB;
  if not CanUse(ADbType) then Exit;
  try
    if not db.Active then Exit;
    if db.EOF and db.BOF then Exit;
    Result := Trim(db.FieldByName(AField).AsString);
  except
    on E: Exception do
    begin
      if IsProgrammingError(E) then raise;
      LogError('Error reading field ' + AField + ' from ' +
        GetEnumName(TypeInfo(TDbType), Ord(ADbType)), E);
      Result := '';
    end;
  end;
end;

procedure TTableFields.SetValue(ADbType: TDbType;
  const AField, AValue: String);
begin
  Store(ADbType, AField, DecodeHTMLEntities(AValue));
end;

procedure TTableFields.Store(ADbType: TDbType; const AField, AValue: String);
var
  bReadOnly: Boolean = False;
  db: TDbf;
  Guard: TDataLayoutGuard;
begin
  if not CanUse(ADbType) then Exit;
  // Read-only media isn't an error worth an exception here: callers such
  // as DownLoadEps' "LookUpDate := today" are best-effort bookkeeping.
  if IsPhysicallyReadOnly(FTables^[ADbType].aDB) then
  begin
    if Assigned(FOnReadOnly) then
      FOnReadOnly(Format(rsNotSavedFieldReadOnly, [STATUS_READONLY_TAG,
        FTables^[ADbType].aDB.TableName, AField,
        DbfReadOnlyReason(FTables^[ADbType].aDB)]));
    Exit;
  end;
  try
    db := FTables^[ADbType].aDB;
    Guard := TDataLayoutGuard.Create(db);
    if not db.Active then Exit;
    bReadOnly := db.ReadOnly;
    db.ReadOnly := False;
    try
      db.Edit;
      db.FieldByName(AField).AsString := AValue;
      db.Post;
    except
      on E: Exception do
      begin
        if IsProgrammingError(E) then raise;
        db.Cancel;
        raise EFileyDatabaseException.CreateFmt(
          rsErrorUpdatingField,
          [db.TableName, AField, AValue, E.Message]);
      end;
    end;
    db.ReadOnly := bReadOnly;
  except
    on E: EFileyDatabaseException do raise;
    on E: Exception do
    begin
      // A bug keeps its own type, rather than becoming a database error.
      if IsProgrammingError(E) then raise;
      raise EFileyDatabaseException.CreateFmt(
        rsUnexpectedSafeSetDbField, [E.Message]);
    end;
  end;
end;

procedure TTableFields.SetLogUndo(AValue: Boolean);
var
  db: TDbf;
begin
  db := FTables^[dbLog].aDB;
  db.Edit;
  db.FieldByName('UNDO').AsBoolean := AValue;
  db.Post;
end;

function TTableFields.GetEps(AIndex: Integer): String;
begin
  Result := GetValue(dbEps, EPS_FIELDS[AIndex]);
end;

function TTableFields.GetList(AIndex: Integer): String;
begin
  Result := GetValue(dbList, LIST_FIELDS[AIndex]);
end;

function TTableFields.GetShows(AIndex: Integer): String;
begin
  Result := GetValue(dbShows, SHOWS_FIELDS[AIndex]);
end;

procedure TTableFields.SetList(AIndex: Integer; const AValue: String);
begin
  SetValue(dbList, LIST_FIELDS[AIndex], AValue);
end;

procedure TTableFields.SetListIfBlank(AIndex: Integer; const AValue: String);
begin
  if GetList(AIndex) = '' then SetList(AIndex, AValue);
end;

end.
