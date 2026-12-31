{ Filey - tcShowsImport.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcShowsImport;

{ Filling SHOWS.DBF from allshows.txt (uShowsImport.TShowsImport): which
  lines give a row and what each row holds, the parse spread over several
  chunks of lines, and Cancel. The rows go into an in-memory dataset with
  SHOWS.DBF's three imported fields, so no .dbf is needed. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, db, memds, uShowsImport;

type
  TShowsImportTests = class(TTestCase)
  private
    FCancel: Boolean;
    FCancelAfterRows: Integer;
    FData: TMemDataset;
    FLines: TStringList;
    FProgressCalls: Integer;
    function CancelCheck: Boolean;
    function NewImport: TShowsImport;
    procedure RowProgress(Sender: TShowsImport; ALine, AAdded: Integer);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure HeaderBlankAndShortLinesGiveNoRow;
    procedure RowHoldsDecodedTitleDirAndKey;
    procedure ManyLinesAcrossChunks;
    procedure AppendsEveryRow;
    procedure CancelStopsParse;
    procedure CancelStopsAppend;
  end;

implementation

const
  HEADER = 'title,directory,tvrage,TVmaze,start date,end date';

procedure TShowsImportTests.SetUp;
begin
  FLines := TStringList.Create;
  FLines.Add(HEADER);
  FData := TMemDataset.Create(nil);
  FData.FieldDefs.Add('TITLE', ftString, 100);
  FData.FieldDefs.Add('DIRECTORY', ftString, 50);
  FData.FieldDefs.Add('SEARCHTHIS', ftString, 254);
  FData.CreateTable;
  FData.Open;
  FCancel := False;
  FCancelAfterRows := -1;
  FProgressCalls := 0;
end;

procedure TShowsImportTests.TearDown;
begin
  FData.Free;
  FLines.Free;
end;

function TShowsImportTests.CancelCheck: Boolean;
begin
  Result := FCancel or
    ((FCancelAfterRows >= 0) and (FData.RecordCount >= FCancelAfterRows));
end;

function TShowsImportTests.NewImport: TShowsImport;
begin
  Result := TShowsImport.Create(FLines);
  Result.OnQueryCancel := @CancelCheck;
  Result.OnRowProgress := @RowProgress;
end;

procedure TShowsImportTests.RowProgress(Sender: TShowsImport;
  ALine, AAdded: Integer);
begin
  Inc(FProgressCalls);
end;

procedure TShowsImportTests.HeaderBlankAndShortLinesGiveNoRow;
var
  Import: TShowsImport;
  sTitle, sDir, sKey: String;
begin
  FLines.Add('Alpha,alpha,1,2,Jan 2000,Feb 2001');
  FLines.Add('   ');
  FLines.Add('Short,short');
  FLines.Add(',,,,,');
  FLines.Add('Beta,beta,3');
  Import := NewImport;
  try
    AssertTrue('parsed', Import.Parse);
    AssertFalse('header', Import.RowAt(0, sTitle, sDir, sKey));
    AssertTrue('Alpha', Import.RowAt(1, sTitle, sDir, sKey));
    AssertFalse('blank', Import.RowAt(2, sTitle, sDir, sKey));
    AssertFalse('two fields', Import.RowAt(3, sTitle, sDir, sKey));
    AssertFalse('empty fields', Import.RowAt(4, sTitle, sDir, sKey));
    AssertTrue('Beta', Import.RowAt(5, sTitle, sDir, sKey));
    AssertFalse('past the end', Import.RowAt(6, sTitle, sDir, sKey));
  finally
    Import.Free;
  end;
end;

procedure TShowsImportTests.RowHoldsDecodedTitleDirAndKey;
var
  Import: TShowsImport;
  sTitle, sDir, sKey: String;
begin
  FLines.Add(' Tom &amp; Jerry , TomJerry ,1');
  Import := NewImport;
  try
    Import.Parse;
    AssertTrue(Import.RowAt(1, sTitle, sDir, sKey));
    AssertEquals('Tom & Jerry', sTitle);
    AssertEquals('TomJerry', sDir);
    AssertEquals(ShowsSearchKey('Tom & Jerry', 'TomJerry'), sKey);
    AssertEquals('key form', '|', sKey[1]);
    AssertEquals('key form', '|', sKey[Length(sKey)]);
  finally
    Import.Free;
  end;
end;

procedure TShowsImportTests.ManyLinesAcrossChunks;
var
  i: Integer;
  Import: TShowsImport;
  sTitle, sDir, sKey: String;
begin
  // Several parse chunks (of 500 lines), the last one partial.
  for i := 1 to 1234 do FLines.Add(Format('Show %d,show%d,%d', [i, i, i]));
  Import := NewImport;
  try
    AssertTrue(Import.Parse);
    for i := 1 to 1234 do
    begin
      AssertTrue(IntToStr(i), Import.RowAt(i, sTitle, sDir, sKey));
      AssertEquals(Format('Show %d', [i]), sTitle);
    end;
  finally
    Import.Free;
  end;
end;

procedure TShowsImportTests.AppendsEveryRow;
var
  i: Integer;
  Import: TShowsImport;
begin
  for i := 1 to 600 do FLines.Add(Format('Show %d,show%d,%d', [i, i, i]));
  FLines.Add('');
  Import := NewImport;
  try
    Import.Parse;
    AssertEquals('added', 600, Import.AppendTo(FData));
    AssertEquals('rows', 600, FData.RecordCount);
    AssertEquals('progress every 250 rows', 2, FProgressCalls);
    FData.First;
    AssertEquals('Show 1', FData.FieldByName('TITLE').AsString);
    AssertEquals('show1', FData.FieldByName('DIRECTORY').AsString);
    AssertEquals(ShowsSearchKey('Show 1', 'show1'),
      FData.FieldByName('SEARCHTHIS').AsString);
  finally
    Import.Free;
  end;
end;

procedure TShowsImportTests.CancelStopsParse;
var
  Import: TShowsImport;
begin
  FLines.Add('Alpha,alpha,1');
  FCancel := True;
  Import := NewImport;
  try
    AssertFalse(Import.Parse);
  finally
    Import.Free;
  end;
end;

procedure TShowsImportTests.CancelStopsAppend;
var
  i: Integer;
  Import: TShowsImport;
begin
  for i := 1 to 100 do FLines.Add(Format('Show %d,show%d,%d', [i, i, i]));
  Import := NewImport;
  try
    AssertTrue(Import.Parse);
    FCancelAfterRows := 10;
    AssertEquals(10, Import.AppendTo(FData));
  finally
    Import.Free;
  end;
end;

initialization
  RegisterTest(TShowsImportTests);
end.
