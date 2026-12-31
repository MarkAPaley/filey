{ Filey - tcGuards.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

unit tcGuards;

{ Tests that what a guard changes is put back when something fails: the
  cursor (uManagedUtils.TCursorGuard), a critical section and an object's
  memory (uSmart.TLockGuard, TOwned), and a table's exclusive access and its
  controls (uDBFManager.ZapPackTable, CreateAndOpenDBFs). The tables are
  real ones, in a temporary folder. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, fpcunit, testregistry, uDBF, uDBFManager;

type
  TGuardTests = class(TTestCase)
  private
    FDir: String;
    FOwner: TComponent;
    FTables: TDBFArray;
    procedure RefuseToOpen(DataSet: TDataSet);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure CursorComesBackAfterAnError;
    procedure CursorGuardsNest;
    procedure CursorFinishedEarlyStaysPut;
    procedure LockIsLeftAfterAnError;
    procedure LockLeftEarlyStaysLeft;
    procedure OpenedTablesHaveTheirControls;
    procedure OwnedIsFreedAfterAnError;
    procedure OwnedIsFreedOnce;
    procedure ZapEmptiesAndLetsGo;
    procedure ZapLetsGoWhenReopeningFails;
  end;

implementation

uses
  Controls, FileUtil, Forms, uManagedUtils, uSmart;

type
  // Counts its instances' ends.
  TCounted = class
  public
    destructor Destroy; override;
  end;

  // Whether another thread could enter ALock right now (a critical section
  // lets its own thread in again, so that has to be asked elsewhere).
  TLockProbe = class(TThread)
  private
    FFree: Boolean;
    FLock: ^TRTLCriticalSection;
  protected
    procedure Execute; override;
  end;

var
  Freed: Integer;

destructor TCounted.Destroy;
begin
  Inc(Freed);
  inherited Destroy;
end;

procedure TLockProbe.Execute;
begin
  FFree := TryEnterCriticalSection(FLock^) <> 0;
  if FFree then LeaveCriticalSection(FLock^);
end;

function IsLockFree(var ALock: TRTLCriticalSection): Boolean;
var
  Probe: TLockProbe;
  ProbeOwner: specialize TOwned<TLockProbe>;
begin
  Probe := ProbeOwner.Own(TLockProbe.Create(True));
  Probe.FLock := @ALock;
  Probe.Start;
  Probe.WaitFor;
  Result := Probe.FFree;
end;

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
  Screen.Cursor := crDefault;
  FOwner.Free;
  DeleteDirectory(FDir, False);
end;

procedure TGuardTests.RefuseToOpen(DataSet: TDataSet);
begin
  raise EDatabaseError.Create('refused by the test');
end;

procedure TGuardTests.CursorComesBackAfterAnError;

  procedure Fail;
  var
    Cursor: TCursorGuard;
  begin
    Cursor.Start(crHourGlass);
    AssertEquals('while busy', crHourGlass, Screen.Cursor);
    raise EDatabaseError.Create('from the test');
  end;

begin
  try
    Fail;
  except
    on EDatabaseError do ;
  end;
  AssertEquals(crDefault, Screen.Cursor);
end;

procedure TGuardTests.CursorGuardsNest;

  procedure Inner;
  var
    Cursor: TCursorGuard;
  begin
    Cursor.Start(crHourGlass);
  end;

var
  Cursor: TCursorGuard;
begin
  Cursor.Start(crAppStart);
  Inner;
  AssertEquals('the outer one again', crAppStart, Screen.Cursor);
  Cursor.Finish;
  AssertEquals(crDefault, Screen.Cursor);
end;

procedure TGuardTests.CursorFinishedEarlyStaysPut;

  procedure Early;
  var
    Cursor: TCursorGuard;
  begin
    Cursor.Start(crHourGlass);
    Cursor.Finish;
    Screen.Cursor := crAppStart;
  end;

begin
  Early;
  AssertEquals(crAppStart, Screen.Cursor);
end;

procedure TGuardTests.LockIsLeftAfterAnError;
var
  CS: TRTLCriticalSection;

  procedure Fail;
  var
    Lock: TLockGuard;
  begin
    Lock.Enter(CS);
    AssertFalse('while held', IsLockFree(CS));
    raise EDatabaseError.Create('from the test');
  end;

begin
  InitCriticalSection(CS);
  try
    try
      Fail;
    except
      on EDatabaseError do ;
    end;
    AssertTrue('afterwards', IsLockFree(CS));
  finally
    DoneCriticalSection(CS);
  end;
end;

procedure TGuardTests.LockLeftEarlyStaysLeft;
var
  CS: TRTLCriticalSection;

  procedure Early;
  var
    Lock: TLockGuard;
  begin
    Lock.Enter(CS);
    Lock.Leave;
    AssertTrue('left early', IsLockFree(CS));
    // Held by hand: the guard's end must not let go of this one.
    EnterCriticalSection(CS);
  end;

begin
  InitCriticalSection(CS);
  try
    Early;
    AssertFalse('still held', IsLockFree(CS));
    LeaveCriticalSection(CS);
    AssertTrue('afterwards', IsLockFree(CS));
  finally
    DoneCriticalSection(CS);
  end;
end;

procedure TGuardTests.OwnedIsFreedAfterAnError;

  procedure Fail;
  var
    Owner: specialize TOwned<TCounted>;
  begin
    AssertTrue('returned', Assigned(Owner.Own(TCounted.Create)));
    raise EDatabaseError.Create('from the test');
  end;

begin
  Freed := 0;
  try
    Fail;
  except
    on EDatabaseError do ;
  end;
  AssertEquals(1, Freed);
end;

procedure TGuardTests.OwnedIsFreedOnce;

  procedure Early;
  var
    Item: TCounted;
    Owner: specialize TOwned<TCounted>;
  begin
    Item := Owner.Own(TCounted.Create);
    Owner.Own(Item);
    AssertEquals('given the same one again', 0, Freed);
    Owner.Own(TCounted.Create);
    AssertEquals('given another', 1, Freed);
    Owner.FreeInstance;
    AssertEquals('freed early', 2, Freed);
    AssertFalse('nil is fine', Assigned(Owner.Own(nil)));
  end;

begin
  Freed := 0;
  Early;
  AssertEquals('at the end', 2, Freed);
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

procedure TGuardTests.ZapLetsGoWhenReopeningFails;
var
  bRaised: Boolean = False;
begin
  with FTables[dbLog].aDB do
  begin
    Append;
    Post;
    BeforeOpen := @RefuseToOpen;
    try
      ZapPackTable(FTables[dbLog].aDB);
    except
      on EDatabaseError do bRaised := True;
    end;
    AssertTrue('the error is passed on', bRaised);
    AssertFalse('controls disabled', ControlsDisabled);
    AssertFalse('exclusive', Exclusive);
    AssertFalse('deleted shown', ShowDeleted);
  end;
end;

initialization
  RegisterTest(TGuardTests);
end.
