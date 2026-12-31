{ Filey - uSmart.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uSmart

   The RAII records that need only the RTL (and uStrings): TSmart<T>, which owns
   an instance of any class with a parameterless constructor, its aliases,
   and TSmartFileStream; TOwned<T>, for an object made some other way. Each
   frees its instance when it goes out of scope. TLockGuard leaves a
   critical section the same way.

   Kept apart from uManagedUtils, which brings in the LCL, so that units
   without it (uMKVReader, uReleaseGroup, ...) can use these too. No unit
   that uses the LCL belongs in the uses clauses here. uManagedUtils
   declares the same names, for the units that use that one.
============================================================================== }

unit uSmart;

{$mode objfpc}{$H+}
{$MODESWITCH ADVANCEDRECORDS}

interface

uses
  Classes, SysUtils;

type
  { TSmart<T> }
  // NOTE: FPC does not implement the Delphi-style "constructor" generic
  // constraint (declaring it is a parse error: "Illegal expression"). It
  // isn't needed here anyway: FPC type-checks a generic's body at
  // specialization time rather than declaration time, so "T.Create" below
  // is checked, and resolved, against the real concrete type for each
  // specialization (e.g. literally as TBitmap.Create) - it correctly runs
  // that class's full constructor chain with no extra constraint required.
  // This is exactly why TForm cannot be a TSmart<T> specialization: its
  // real constructor requires an AOwner argument, so "T.Create" (no args)
  // would fail to specialize for it. See uManagedUtils.TSmartForm
  // instead.
  generic TSmart<T: class> = record
  private
    FInstance: T;
    FOwner: TComponent;
    FName: String;
    function GetValue: T;

  public
    // DO NOT REASSIGN a populated TSmart<T> variable - "L := Make(a);
    // L := Make(b);" produces a double-free/access violation plus a leak
    // of the first instance. The compiler bitwise-copies the record on
    // assignment and then finalizes BOTH the old and new copies, so the
    // first instance is freed twice (once via the overwritten source
    // reference, once via L's own Finalize) and leaked once (nothing ever
    // freed the object the first Make(a) allocated).

    // Fresh assignment into an empty/newly-declared variable IS safe and
    // is the normal pattern used throughout this codebase - e.g.
    // "L := SomeFunctionReturningTSmart(...)" as a function result (RVO
    // writes directly into L, verified on FPC 3.2.2) or
    // "Busy := TSmartBusyState.Start(...)" as the first assignment to Busy
    // in that scope. The danger is specifically a SECOND assignment into a
    // variable that already holds an instance.

    // A guarding class operator Copy was tried and reverted: FPC enforces
    // constref on Copy's source parameter at the compiler level (it is not
    // a Delphi-style convention that can be cast around), so there is no
    // way to null out the source's FInstance from inside Copy to prevent
    // the double free. Every documented FPC Copy operator, including
    // FPC's own management-operators feature announcement, is written to
    // never mutate its source - a shared-ownership/refcounting redesign
    // is the correct fix if this is ever needed, not a workaround here.
    class operator Finalize(var aRecord: TSmart);
    class operator Initialize(var aRecord: TSmart);
    // A scan of this codebase (see git history) found no existing call
    // site that reassigns a populated TSmart<T> variable - this comment
    // exists so the first one that ever does gets written correctly.
    procedure FreeInstance;
    procedure Setup(AOwner: TComponent);
    procedure SetValue(AValue: T);
    function TakeValue: T;
    property Name: String read FName write FName;
    property Value: T read GetValue;
  end;

  // For an initial capacity: SetValue(TStringBuilder.Create(Capacity)).
  // Capacity must not be 0: FPC's builder grows by doubling, so the first
  // Append to a Create(0) builder loops forever (seen on FPC 3.3.1). Where
  // it comes from a Length that can be 0, add something: Length(s) + 16.
  TSmartStringBuilder = specialize TSmart<TStringBuilder>;
  TSmartStrings = specialize TSmart<TStringList>;

  { TSmartFileStream }
  TSmartFileStream = record
  private
    FFileName: String;
    FInstance: TFileStream;
    FMode: word;
    function GetExists: Boolean;
    function GetValue: TFileStream;

  public
    class operator Finalize(var aRecord: TSmartFileStream);
    class operator Initialize(var aRecord: TSmartFileStream);
    procedure Open(const AFileName: String; Mode: word);
    procedure Setup(const AFileName: String; Mode: word);
    property Exists: Boolean read GetExists;
    property Value: TFileStream read GetValue;
  end;

  { TOwned<T> }
  // Frees an object it is given, for a class whose constructor takes
  // arguments (TSmart<T> makes its own instance):
  //   Zip := ZipOwner.Own(TSourceZipBuilder.Create(...));
  // Several of these in one routine are freed in no particular order: where
  // the order matters, use FreeInstance. Don't copy one that holds an
  // object (same rule as TSmart<T>).
  generic TOwned<T: class> = record
  private
    FInstance: T;

  public
    class operator Finalize(var aRecord: TOwned);
    class operator Initialize(var aRecord: TOwned);
    // Frees it before the end of the scope. Safe to call twice.
    procedure FreeInstance;
    // Returns AValue, which may be nil. Frees what was held before.
    function Own(AValue: T): T;
  end;

  { TLockGuard }
  // Holds a critical section for the rest of the scope, on every way out of
  // it. Don't copy one that is holding a lock.
  // System's types and functions by name: the Windows unit has its own.
  TLockGuard = record
  private
    FLock: ^System.TRTLCriticalSection;

  public
    class operator Finalize(var aRecord: TLockGuard);
    class operator Initialize(var aRecord: TLockGuard);
    procedure Enter(var ALock: System.TRTLCriticalSection);
    // Leaves it before the end of the scope. Safe to call twice.
    procedure Leave;
  end;

implementation

uses
  uStrings;

class operator TSmart.Finalize(var aRecord: TSmart);
begin
  if Assigned(aRecord.FInstance) then
  begin
    aRecord.FInstance.Free;
    aRecord.FInstance := nil;
  end;
end;

procedure TSmart.FreeInstance;
begin
  if Assigned(FInstance) then
  begin
    if Assigned(FInstance) then
    begin
      FInstance.Free;
      FInstance := nil;
    end;
  end;
end;

function TSmart.GetValue: T;
begin
  if not Assigned(FInstance) then
    // Call through the generic type T itself (not an untyped TClass
    // variable): T.Create specialises to the real, concrete constructor
    // (e.g. TBitmap.Create) for each instantiation and runs its full
    // initialisation chain. Calling "TClass(T).Create" instead is a
    // classic FPC/Delphi trap: TObject.Create is not virtual, so a call
    // through a plain TClass variable resolves statically to
    // TObject.Create alone. NewInstance still allocates a correctly
    // sized block (it *is* virtual), but none of TGraphic/TCustomBitmap's
    // own constructor code runs, leaving fields such as FSharedImage nil
    // and causing a GPF the moment something like Canvas is touched.
    FInstance := T.Create;
  Result := FInstance;
end;

class operator TSmart.Initialize(var aRecord: TSmart);
begin
  aRecord.FInstance := nil;
  aRecord.FOwner := nil;
end;

procedure TSmart.Setup(AOwner: TComponent);
begin
  FOwner := AOwner;
  if Assigned(FInstance) then FreeAndNil(FInstance);
end;

procedure TSmart.SetValue(AValue: T);
begin
  if Assigned(FInstance) and (FInstance <> AValue) then FInstance.Free;
  FInstance := AValue;
end;

function TSmart.TakeValue: T;
begin
  Result := FInstance;
  FInstance := nil;
end;

class operator TSmartFileStream.Finalize(var aRecord: TSmartFileStream);
begin
  FreeAndNil(aRecord.FInstance);
end;

function TSmartFileStream.GetExists: Boolean;
begin
  Result := FileExists(FFileName);
end;

function TSmartFileStream.GetValue: TFileStream;
begin
  if not Assigned(FInstance) then
  begin
    if (FMode <> fmCreate) and not Exists then
      raise EFOpenError.CreateFmt(rsFileMissing, [FFileName]);
    FInstance := TFileStream.Create(FFileName, FMode);
  end;
  Result := FInstance;
end;

class operator TSmartFileStream.Initialize(var aRecord: TSmartFileStream);
begin
  aRecord.FInstance := nil;
end;

procedure TSmartFileStream.Open(const AFileName: String; Mode: word);
begin
  if FInstance <> nil then FreeAndNil(FInstance);
  FInstance := TFileStream.Create(AFileName, Mode);
end;

procedure TSmartFileStream.Setup(const AFileName: String; Mode: word);
begin
  FFileName := AFileName;
  FMode := Mode;
  if Assigned(FInstance) then FreeAndNil(FInstance);
end;

class operator TOwned.Finalize(var aRecord: TOwned);
begin
  aRecord.FreeInstance;
end;

procedure TOwned.FreeInstance;
begin
  FreeAndNil(FInstance);
end;

class operator TOwned.Initialize(var aRecord: TOwned);
begin
  aRecord.FInstance := nil;
end;

function TOwned.Own(AValue: T): T;
begin
  if FInstance <> AValue then FreeInstance;
  FInstance := AValue;
  Result := AValue;
end;

procedure TLockGuard.Enter(var ALock: System.TRTLCriticalSection);
begin
  Leave;
  System.EnterCriticalSection(ALock);
  FLock := @ALock;
end;

class operator TLockGuard.Finalize(var aRecord: TLockGuard);
begin
  aRecord.Leave;
end;

class operator TLockGuard.Initialize(var aRecord: TLockGuard);
begin
  aRecord.FLock := nil;
end;

procedure TLockGuard.Leave;
begin
  if FLock = nil then Exit;
  System.LeaveCriticalSection(FLock^);
  FLock := nil;
end;

end.
