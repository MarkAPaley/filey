{ Filey - tcSourceZip.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcSourceZip;

{ Making filey-src.zip (uSourceZip): what goes in it and under which
  names, the .part file that only replaces the last good zip when it is
  whole, Cancel, and the checks of the file lists against the folder.
  Each test works in its own temporary folder: src (with resources and
  languages beside it) and a SHOWS.DBF elsewhere. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uSourceZip;

type
  TSourceZipTests = class(TTestCase)
  private
    FCancelAfter: Integer;
    FDir: String;
    FStarted: TStringList;
    FSrc: String;
    FZip: String;
    function Builder: TSourceZipBuilder;
    function CancelCheck: Boolean;
    function EntryNames: String;
    procedure OnStartFile(Sender: TObject; const AFileName: String);
    procedure WriteText(const AFileName, AText: String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ZipsListedFilesShowsAndLanguages;
    procedure ReportsEachFileAsItStarts;
    procedure ReplacesOldZipAndCopies;
    procedure CancelKeepsOldZip;
    procedure MissingFileFailsAndKeepsOldZip;
    procedure FindsMissingFiles;
    procedure FindsUnlistedFiles;
  end;

implementation

uses
  FileUtil, LazFileUtils, Zipper;

const
  SOURCES: array[0..1] of String = ('uA.pas', 'b.lfm');
  RESOURCES: array[0..0] of String = ('tool.exe');

procedure TSourceZipTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-srczip-' + IntToStr(GetProcessID) + PathDelim;
  FSrc := FDir + 'src' + PathDelim;
  ForceDirectories(FSrc + 'resources');
  ForceDirectories(FSrc + 'languages');
  WriteText(FSrc + 'uA.pas', 'unit uA;');
  WriteText(FSrc + 'b.lfm', 'object B');
  WriteText(FSrc + 'resources' + PathDelim + 'tool.exe', 'MZ');
  WriteText(FSrc + 'languages' + PathDelim + 'filey.de.po', 'msgid ""');
  WriteText(FSrc + 'languages' + PathDelim + 'filey.pot', 'msgid ""');
  WriteText(FDir + 'SHOWS.DBF', 'dbf');
  FZip := FSrc + 'filey-src.zip';
  FStarted := TStringList.Create;
  FCancelAfter := -1;
end;

procedure TSourceZipTests.TearDown;
begin
  FStarted.Free;
  DeleteDirectory(FDir, False);
end;

function TSourceZipTests.Builder: TSourceZipBuilder;
begin
  Result := TSourceZipBuilder.Create(FSrc, FSrc + 'resources',
    FDir + 'SHOWS.DBF', FZip);
  Result.SetFileLists(SOURCES, RESOURCES);
  Result.OnStartFile := @OnStartFile;
  Result.OnQueryCancel := @CancelCheck;
end;

// Cancel once FCancelAfter files have started (never if negative).
function TSourceZipTests.CancelCheck: Boolean;
begin
  Result := (FCancelAfter >= 0) and (FStarted.Count >= FCancelAfter);
end;

// The zip's entry names, sorted, comma-separated.
function TSourceZipTests.EntryNames: String;
var
  i: Integer;
  SL: TStringList;
  Unz: TUnZipper;
begin
  SL := TStringList.Create;
  Unz := TUnZipper.Create;
  try
    Unz.FileName := FZip;
    Unz.Examine;
    for i := 0 to Unz.Entries.Count - 1 do
      SL.Add(Unz.Entries[i].ArchiveFileName);
    SL.Sort;
    Result := SL.CommaText;
  finally
    Unz.Free;
    SL.Free;
  end;
end;

procedure TSourceZipTests.OnStartFile(Sender: TObject; const AFileName: String);
begin
  FStarted.Add(ExtractFileName(AFileName));
end;

procedure TSourceZipTests.WriteText(const AFileName, AText: String);
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.Text := AText;
    SL.SaveToFile(AFileName);
  finally
    SL.Free;
  end;
end;

procedure TSourceZipTests.ZipsListedFilesShowsAndLanguages;
var
  sError: String;
  Zip: TSourceZipBuilder;
  Zipped: TStringList;
begin
  Zipped := TStringList.Create;
  Zip := Builder;
  try
    AssertTrue('result', Zip.Build(Zipped, sError) = szDone);
    AssertEquals('error', '', sError);
    // Without their folders, except the translations; SHOWS.DBF too.
    // (EntryNames sorts ignoring case.)
    AssertEquals('b.lfm,languages/filey.de.po,languages/filey.pot,' +
      'SHOWS.DBF,tool.exe,uA.pas', EntryNames);
    AssertEquals('files listed', 6, Zipped.Count);
    AssertFalse('.part left behind', FileExists(FZip + '.part'));
  finally
    Zip.Free;
    Zipped.Free;
  end;
end;

procedure TSourceZipTests.ReportsEachFileAsItStarts;
var
  sError: String;
  Zip: TSourceZipBuilder;
  Zipped: TStringList;
begin
  Zipped := TStringList.Create;
  Zip := Builder;
  try
    Zip.Build(Zipped, sError);
    AssertEquals(6, FStarted.Count);
    AssertEquals('uA.pas', FStarted[0]);
  finally
    Zip.Free;
    Zipped.Free;
  end;
end;

procedure TSourceZipTests.ReplacesOldZipAndCopies;
var
  sCopy, sError: String;
  Zip: TSourceZipBuilder;
  Zipped: TStringList;
begin
  WriteText(FZip, 'old zip');
  sCopy := FDir + 'data' + PathDelim + 'filey-src.zip';
  ForceDirectories(ExtractFileDir(sCopy));
  Zipped := TStringList.Create;
  Zip := Builder;
  try
    Zip.CopyTo := sCopy;
    AssertTrue(Zip.Build(Zipped, sError) = szDone);
    AssertEquals('replaced', 6, Length(EntryNames.Split([','])));
    AssertTrue('copied', FileExists(sCopy));
    AssertEquals('same size', FileSize(FZip), FileSize(sCopy));
  finally
    Zip.Free;
    Zipped.Free;
  end;
end;

procedure TSourceZipTests.CancelKeepsOldZip;
var
  sError: String;
  Zip: TSourceZipBuilder;
  Zipped: TStringList;
begin
  WriteText(FZip, 'old zip');
  FCancelAfter := 2;
  Zipped := TStringList.Create;
  Zip := Builder;
  try
    AssertTrue('result', Zip.Build(Zipped, sError) = szCanceled);
    AssertTrue('stopped early', FStarted.Count < 6);
    AssertFalse('.part left behind', FileExists(FZip + '.part'));
    AssertEquals('old zip kept', 'old zip' + LineEnding,
      ReadFileToString(FZip));
  finally
    Zip.Free;
    Zipped.Free;
  end;
end;

procedure TSourceZipTests.MissingFileFailsAndKeepsOldZip;
var
  sError: String;
  Zip: TSourceZipBuilder;
  Zipped: TStringList;
begin
  WriteText(FZip, 'old zip');
  DeleteFile(FSrc + 'b.lfm');
  Zipped := TStringList.Create;
  Zip := Builder;
  try
    AssertTrue('result', Zip.Build(Zipped, sError) = szFailed);
    AssertTrue('error given', sError <> '');
    AssertFalse('.part left behind', FileExists(FZip + '.part'));
    AssertEquals('old zip kept', 'old zip' + LineEnding,
      ReadFileToString(FZip));
  finally
    Zip.Free;
    Zipped.Free;
  end;
end;

procedure TSourceZipTests.FindsMissingFiles;
var
  Missing: TStringList;
begin
  Missing := TStringList.Create;
  try
    FindMissingSourceFiles(SOURCES, RESOURCES, FSrc, FSrc + 'resources',
      Missing);
    AssertEquals('none missing', 0, Missing.Count);
    DeleteFile(FSrc + 'uA.pas');
    DeleteFile(FSrc + 'resources' + PathDelim + 'tool.exe');
    FindMissingSourceFiles(SOURCES, RESOURCES, FSrc, FSrc + 'resources',
      Missing);
    AssertEquals(2, Missing.Count);
    AssertEquals('uA.pas', Missing[0]);
    AssertEquals('resources' + PathDelim + 'tool.exe', Missing[1]);
  finally
    Missing.Free;
  end;
end;

procedure TSourceZipTests.FindsUnlistedFiles;
var
  Unlisted: TStringList;
begin
  Unlisted := TStringList.Create;
  try
    FindUnlistedSourceFiles(SOURCES, FSrc, Unlisted);
    AssertEquals('none unlisted', 0, Unlisted.Count);
    WriteText(FSrc + 'uNew.pas', 'unit uNew;');
    WriteText(FSrc + 'notes.txt', 'not source');
    FindUnlistedSourceFiles(SOURCES, FSrc, Unlisted);
    AssertEquals('only the source file', 'uNew.pas', Unlisted.CommaText);
  finally
    Unlisted.Free;
  end;
end;

initialization
  RegisterTest(TSourceZipTests);
end.
