{ Filey - tcResourceExtractor.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcResourceExtractor;

{ Putting files from filey-src.zip on disk (uResourceExtractor): extracting
  what is missing, replacing what is stale, never replacing a seed file,
  several files at once, and reporting only while asked to.

  Each test builds its own small zip in a temporary folder and extracts
  into a "data" folder beside it. uBaseUtils.OpPath - where
  extracted-files.txt is kept - points at that folder for the test, so
  the tests' own config folder stays empty. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uResourceExtractor;

type
  TResourceExtractorTests = class(TTestCase)
  private
    FData: String;
    FDir: String;
    FExtractor: TResourceExtractor;
    FSavedOpPath: UnicodeString;
    FStarted: TStringList;
    FZip: String;
    function DataFile(const AName: String): String;
    procedure OnStart(const AWhat: String);
    function ReadText(const AFileName: String): String;
    procedure WriteText(const AFileName, AText: String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ExtractsMissingFile;
    procedure ReplacesStaleCopy;
    procedure KeepsCurrentCopy;
    procedure OnlyIfMissingNeverReplaces;
    procedure EntryNotInZipFails;
    procedure ExtractsSeveralAtOnce;
    procedure SilentUnlessReporting;
    procedure ReportingCountsWhatWasExtracted;
    procedure ReportingSeveralAtOnce;
    procedure NoEmbeddedZipFailsQuietly;
  end;

implementation

uses
  FileUtil, Zipper, uBaseUtils, uUtils;

procedure TResourceExtractorTests.SetUp;
var
  Zip: TZipper;
  Streams: array[0..3] of TStringStream;
  i: Integer;
const
  Names: array[0..3] of String = ('a.txt', 'b.txt', 'c.txt', 'seed.dbf');
  Texts: array[0..3] of String = ('alpha', 'bravo', 'charlie', 'seed');
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-extract-' + IntToStr(GetProcessID) + PathDelim;
  FData := FDir + 'data' + PathDelim;
  ForceDirectories(FData);
  FZip := FDir + 'src.zip';
  Zip := TZipper.Create;
  try
    Zip.FileName := FZip;
    for i := 0 to High(Names) do
    begin
      Streams[i] := TStringStream.Create(Texts[i]);
      Zip.Entries.AddFileEntry(Streams[i], Names[i]);
    end;
    Zip.ZipAllFiles;
  finally
    Zip.Free;
    for i := 0 to High(Streams) do Streams[i].Free;
  end;
  FSavedOpPath := uBaseUtils.OpPath;
  uBaseUtils.OpPath := UTF8Decode(ExcludeTrailingPathDelimiter(FData));
  FStarted := TStringList.Create;
  FExtractor := TResourceExtractor.Create(nil,
    ExcludeTrailingPathDelimiter(FData), FZip);
  FExtractor.OnStart := @OnStart;
end;

procedure TResourceExtractorTests.TearDown;
begin
  FExtractor.Free;
  FStarted.Free;
  uBaseUtils.OpPath := FSavedOpPath;
  DeleteDirectory(FDir, False);
end;

function TResourceExtractorTests.DataFile(const AName: String): String;
begin
  Result := FData + AName;
end;

procedure TResourceExtractorTests.OnStart(const AWhat: String);
begin
  FStarted.Add(AWhat);
end;

function TResourceExtractorTests.ReadText(const AFileName: String): String;
var
  S: TStringList;
begin
  S := TStringList.Create;
  try
    S.LoadFromFile(AFileName);
    Result := Trim(S.Text);
  finally
    S.Free;
  end;
end;

procedure TResourceExtractorTests.WriteText(const AFileName, AText: String);
var
  S: TStringList;
begin
  S := TStringList.Create;
  try
    S.Text := AText;
    S.SaveToFile(AFileName);
  finally
    S.Free;
  end;
end;

procedure TResourceExtractorTests.ExtractsMissingFile;
begin
  AssertTrue(FExtractor.ExtractFile('a.txt'));
  AssertEquals('alpha', ReadText(DataFile('a.txt')));
end;

procedure TResourceExtractorTests.ReplacesStaleCopy;
begin
  WriteText(DataFile('a.txt'), 'left by an older build');
  AssertTrue(FExtractor.ExtractFile('a.txt'));
  AssertEquals('alpha', ReadText(DataFile('a.txt')));
end;

procedure TResourceExtractorTests.KeepsCurrentCopy;
begin
  AssertTrue(FExtractor.ExtractFile('b.txt'));
  FExtractor.BeginReporting;
  try
    // Already this build's copy: nothing to extract, nothing to announce.
    AssertTrue(FExtractor.ExtractFile('b.txt'));
    AssertEquals('extracted', 0, FExtractor.ExtractedCount);
    AssertEquals('announced', 0, FStarted.Count);
  finally
    FExtractor.EndReporting;
  end;
end;

procedure TResourceExtractorTests.OnlyIfMissingNeverReplaces;
begin
  // A seed file Filey has written to since must survive a new build.
  WriteText(DataFile('seed.dbf'), 'the user''s shows');
  AssertTrue(FExtractor.ExtractFile('seed.dbf', True));
  AssertEquals('the user''s shows', ReadText(DataFile('seed.dbf')));
  // And is still put back when it is missing.
  DeleteFile(DataFile('seed.dbf'));
  AssertTrue(FExtractor.ExtractFile('seed.dbf', True));
  AssertEquals('seed', ReadText(DataFile('seed.dbf')));
end;

procedure TResourceExtractorTests.EntryNotInZipFails;
begin
  AssertFalse(FExtractor.ExtractFile('not-in-zip.txt'));
  AssertFalse(FileExists(DataFile('not-in-zip.txt')));
end;

procedure TResourceExtractorTests.ExtractsSeveralAtOnce;
var
  Present: TBooleanArray;
begin
  WriteText(DataFile('seed.dbf'), 'mine');
  Present := FExtractor.ExtractFiles(
    ['a.txt', 'b.txt', 'c.txt', 'seed.dbf', 'not-in-zip.txt'],
    [False, False, False, True, False]);
  AssertEquals(5, Length(Present));
  AssertTrue('a', Present[0]);
  AssertTrue('b', Present[1]);
  AssertTrue('c', Present[2]);
  AssertTrue('seed', Present[3]);
  AssertFalse('not in zip', Present[4]);
  AssertEquals('alpha', ReadText(DataFile('a.txt')));
  AssertEquals('bravo', ReadText(DataFile('b.txt')));
  AssertEquals('charlie', ReadText(DataFile('c.txt')));
  AssertEquals('mine', ReadText(DataFile('seed.dbf')));
end;

procedure TResourceExtractorTests.SilentUnlessReporting;
begin
  AssertTrue(FExtractor.ExtractFile('a.txt'));
  FExtractor.ExtractFiles(['b.txt', 'c.txt'], []);
  AssertEquals('announced', 0, FStarted.Count);
  AssertEquals('extracted', 0, FExtractor.ExtractedCount);
  AssertFalse(FExtractor.Reporting);
end;

procedure TResourceExtractorTests.ReportingCountsWhatWasExtracted;
begin
  FExtractor.BeginReporting;
  try
    AssertTrue(FExtractor.Reporting);
    AssertTrue(FExtractor.ExtractFile('a.txt'));
    AssertEquals(1, FExtractor.ExtractedCount);
    AssertEquals(1, FStarted.Count);
    AssertEquals('a.txt', FStarted[0]);
  finally
    FExtractor.EndReporting;
  end;
  AssertFalse(FExtractor.Reporting);
  // BeginReporting starts the count again.
  FExtractor.BeginReporting;
  AssertEquals(0, FExtractor.ExtractedCount);
  FExtractor.EndReporting;
end;

procedure TResourceExtractorTests.ReportingSeveralAtOnce;
begin
  FExtractor.BeginReporting;
  try
    FExtractor.ExtractFiles(['a.txt', 'b.txt', 'c.txt'], []);
    AssertEquals(3, FExtractor.ExtractedCount);
    // One announcement naming them all, as the Progress page shows it.
    AssertEquals(1, FStarted.Count);
    AssertEquals('a.txt, b.txt, c.txt', FStarted[0]);
  finally
    FExtractor.EndReporting;
  end;
end;

procedure TResourceExtractorTests.NoEmbeddedZipFailsQuietly;
var
  MS: TMemoryStream;
begin
  // The test program carries no FILEY-SRC.ZIP resource: both report
  // failure (and log it) rather than raise, and leave nothing behind.
  AssertFalse(FExtractor.ExtractEmbeddedZip('filey-src.zip'));
  AssertFalse(FileExists(DataFile('filey-src.zip')));
  AssertFalse(FileExists(DataFile('filey-src.zip.part')));
  MS := ReadFromEmbeddedZip('license.txt');
  AssertNull(MS);
end;

initialization
  RegisterTest(TResourceExtractorTests);
end.
