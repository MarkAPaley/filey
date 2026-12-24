{ Filey - tcGuards.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

unit tcGuards;

{ Tests that a table's exclusive access and its controls are put back
  (uDBFManager.ZapPackTable, CreateAndOpenDBFs). The tables are real ones,
  in a temporary folder. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uDBF, uDBFManager;

type
  TGuardTests = class(TTestCase)
  private
    FDir: String;
    FOwner: TComponent;
    FTables: TDBFArray;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure OpenedTablesHaveTheirControls;
    procedure ZapEmptiesAndLetsGo;
  end;

implementation

uses
  FileUtil;

procedure TGuardTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-guards-' + IntToStr(GetProcessID) + PathDelim;
  ForceDirectories(FDir);
  FOwner := TComponent.Create(nil);
  FTables := Default(TDBFArray);
  CreateAndOpenDBFs(FTables, FOwner, FDir, nil, nil, nil);
end;

procedure TGuardTests.TearDown;
begin
  FOwner.Free;
  DeleteDirectory(FDir, False);
end;

procedure TGuardTests.OpenedTablesHaveTheirControls;
var
  t: TDbType;
begin
  for t in TDbType do
  begin
    AssertTrue(FTables[t].aDB.Name + ' open', FTables[t].aDB.Active);
    AssertFalse(FTables[t].aDB.Name, FTables[t].aDB.ControlsDisabled);
  end;
end;

procedure TGuardTests.ZapEmptiesAndLetsGo;
begin
  with FTables[dbLog].aDB do
  begin
    Append;
    Post;
    AssertEquals('before', 1, ExactRecordCount);
    ZapPackTable(FTables[dbLog].aDB);
    AssertEquals('after', 0, ExactRecordCount);
    AssertTrue('open', Active);
    AssertFalse('exclusive', Exclusive);
    AssertFalse('controls disabled', ControlsDisabled);
    AssertFalse('deleted shown', ShowDeleted);
  end;
end;

initialization
  RegisterTest(TGuardTests);
end.
