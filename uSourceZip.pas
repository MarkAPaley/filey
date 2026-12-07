{ Filey - uSourceZip.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uSourceZip

   Making filey-src.zip, as Tools > ZIP Source Code does (TForm1.
   actZipSourcesExecute): cSourceFiles from the source folder and
   cResourceFiles from its resources folder (both in zipsources.inc, which
   bundleme.sh reads too), a snapshot of SHOWS.DBF, and languages/*.po and
   *.pot, which keep their folder in the zip.

   FindMissingSourceFiles and FindUnlistedSourceFiles check the lists
   against the folder first: a listed file that isn't there would stop the
   zip part-way, and a source file that isn't listed would leave the zip
   unable to build Filey.

   TSourceZipBuilder needs nothing from TForm1: the folders and files are
   handed in, and progress and Cancel go through its events. The form
   keeps the dialogs, the Progress page and SHOWS.DBF itself (rebuilt and
   posted before the zip is made). Tested in tests/tcSourceZip.pas.
============================================================================== }

unit uSourceZip;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Zipper;

const
  // cSourceFiles and cResourceFiles.
  {$I zipsources.inc}
  // The files in the source folder that building Filey needs: each must be
  // in cSourceFiles (FindUnlistedSourceFiles). bundleme.sh checks the same.
  SOURCE_MASKS = '*.pas;*.pp;*.inc;*.lfm;*.lpr;*.lpi';

type
  TSourceZipResult = (szDone, szCanceled, szFailed);
  // True once the user has asked to stop.
  TZipCancelCheck = function: Boolean of object;

  TSourceZipBuilder = class
  private
    FCopyTo: String;
    FOnProgress: Zipper.TProgressEvent;
    FOnQueryCancel: TZipCancelCheck;
    FOnStartFile: Zipper.TOnStartFileEvent;
    FResourceDir: String;
    FResourceFiles: array of String;
    FShowsDBF: String;
    FSourceDir: String;
    FSourceFiles: array of String;
    FZipFileName: String;
    FZipper: TZipper;
    procedure AddEntry(const AFileName, AArchiveName: String;
      AZipped: TStrings);
    function Canceled: Boolean;
    procedure ZipperProgress(Sender: TObject; const Pct: Double);
    procedure ZipperStartFile(Sender: TObject; const AFileName: String);
  public
    // The zip is made as AZipFileName from cSourceFiles in ASourceDir,
    // cResourceFiles in AResourceDir, a copy of AShowsDBF ('' for none),
    // and ASourceDir's languages folder.
    constructor Create(const ASourceDir, AResourceDir, AShowsDBF,
      AZipFileName: String);
    // Zips into AZipFileName + '.part', and only when that is whole puts
    // it in place of AZipFileName, then copies it to CopyTo (if set). A
    // zip that is cancelled or fails leaves the last good one alone.
    // AZipped gets every file put in the zip, in order. When it fails,
    // AError says why (it is logged too).
    function Build(AZipped: TStrings; out AError: String): TSourceZipResult;
    // Lists other than cSourceFiles and cResourceFiles (for the tests).
    procedure SetFileLists(const ASourceFiles, AResourceFiles: array of String);
    // Where the finished zip is copied to as well (filey's data folder).
    property CopyTo: String read FCopyTo write FCopyTo;
    // Each file's progress (0-100) as it is compressed.
    property OnProgress: Zipper.TProgressEvent read FOnProgress
      write FOnProgress;
    // Asked as each file starts and while it is compressed; True stops the
    // zip once the file in hand is done.
    property OnQueryCancel: TZipCancelCheck read FOnQueryCancel
      write FOnQueryCancel;
    // A file is starting to be compressed.
    property OnStartFile: Zipper.TOnStartFileEvent read FOnStartFile
      write FOnStartFile;
  end;

// Adds to AMissing each of ASourceFiles not in ASourceDir and each of
// AResourceFiles not in AResourceDir (that one as resources/<name>).
procedure FindMissingSourceFiles(const ASourceFiles,
  AResourceFiles: array of String; const ASourceDir, AResourceDir: String;
  AMissing: TStrings);

// Adds to AUnlisted the name of each SOURCE_MASKS file in ASourceDir that
// isn't in ASourceFiles. Compared ignoring case only where the file system
// does.
procedure FindUnlistedSourceFiles(const ASourceFiles: array of String;
  const ASourceDir: String; AUnlisted: TStrings);

implementation

uses
  FileUtil, LazFileUtils, ZStream, uStrings, uUtils;

procedure FindMissingSourceFiles(const ASourceFiles,
  AResourceFiles: array of String; const ASourceDir, AResourceDir: String;
  AMissing: TStrings);
var
  sName: String;
begin
  for sName in ASourceFiles do
    if not FileExists(CombinePath(ASourceDir, sName)) then AMissing.Add(sName);
  for sName in AResourceFiles do
    if not FileExists(CombinePath(AResourceDir, sName)) then
      AMissing.Add(CombinePath('resources', sName));
end;

procedure FindUnlistedSourceFiles(const ASourceFiles: array of String;
  const ASourceDir: String; AUnlisted: TStrings);
var
  Found: TStringList;
  sFile, sName: String;

  function IsListed(const AFileName: String): Boolean;
  var
    sListed: String;
  begin
    Result := False;
    for sListed in ASourceFiles do
      if CompareFilenames(sListed, AFileName) = 0 then Exit(True);
  end;

begin
  Found := TStringList.Create;
  try
    FindAllFiles(Found, ASourceDir, SOURCE_MASKS, False);
    for sFile in Found do
    begin
      sName := ExtractFileName(sFile);
      if not IsListed(sName) then AUnlisted.Add(sName);
    end;
  finally
    Found.Free;
  end;
end;

{ TSourceZipBuilder }

constructor TSourceZipBuilder.Create(const ASourceDir, AResourceDir,
  AShowsDBF, AZipFileName: String);
begin
  inherited Create;
  FSourceDir := ASourceDir;
  FResourceDir := AResourceDir;
  FShowsDBF := AShowsDBF;
  FZipFileName := AZipFileName;
  SetFileLists(cSourceFiles, cResourceFiles);
end;

procedure TSourceZipBuilder.AddEntry(const AFileName, AArchiveName: String;
  AZipped: TStrings);
var
  NewEntry: TFullZipFileEntry;
begin
  NewEntry := TFullZipFileEntry(FZipper.Entries.AddFileEntry(AFileName));
  NewEntry.ArchiveFileName := AArchiveName;
  NewEntry.CompressionLevel := clmax;
  AZipped.Add(AFileName);
end;

function TSourceZipBuilder.Build(AZipped: TStrings;
  out AError: String): TSourceZipResult;
var
  Languages: TStringList;
  s, sPart, TempShowsDBF, TempShowsDir: String;
begin
  Result := szFailed;
  AError := '';
  sPart := FZipFileName + '.part';
  TempShowsDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'filey-zipsrc-' + IntToStr(GetTickCount64);
  TempShowsDBF := IncludeTrailingPathDelimiter(TempShowsDir) + 'SHOWS.DBF';
  Languages := TStringList.Create;
  FZipper := TZipper.Create;
  try
    try
      FZipper.OnProgress := @ZipperProgress;
      FZipper.OnStartFile := @ZipperStartFile;
      FZipper.FileName := sPart;
      // A snapshot, so the zip has SHOWS.DBF as it was at this moment.
      if (FShowsDBF <> '') and
        not CopyFileForceDir(FShowsDBF, TempShowsDBF) then
        raise Exception.Create(Format(rsZipSnapshotFailed,
          [ExtractFileDir(FShowsDBF), TempShowsDBF]));
      for s in FSourceFiles do
        AddEntry(CombinePath(FSourceDir, s), efn(s), AZipped);
      for s in FResourceFiles do
        AddEntry(CombinePath(FResourceDir, s), efn(s), AZipped);
      if FShowsDBF <> '' then
        AddEntry(TempShowsDBF, efn(TempShowsDBF), AZipped);
      // The translations keep their folder in the archive: filey.lpi
      // embeds them from languages/, so a build from the zip needs them
      // there.
      FindAllFiles(Languages, CombinePath(FSourceDir, 'languages'),
        '*.po;*.pot', False);
      for s in Languages do AddEntry(s, 'languages/' + efn(s), AZipped);
      FZipper.ZipAllFiles;
      if Canceled then
      begin
        DeleteIfExists(sPart);
        Exit(szCanceled);
      end;
      // Windows won't rename over an existing file.
      DeleteIfExists(FZipFileName);
      if not RenameFile(sPart, FZipFileName) then
        raise Exception.Create(Format(rsRenameFailed,
          [SysErrorMessage(GetLastOSError), GetLastOSError, sPart,
          FZipFileName]));
      if (FCopyTo <> '') and not CopyFile(FZipFileName, FCopyTo) then
        LogError('BuildSourceZip: could not copy ' + FZipFileName + ' to ' +
          FCopyTo);
      Result := szDone;
    except
      on E: Exception do
      begin
        if IsProgrammingError(E) then raise;
        AError := E.Message;
        LogError('BuildSourceZip failed', E);
        DeleteIfExists(sPart); // a half-made .part, if there is one
      end;
    end;
  finally
    FreeAndNil(FZipper);
    Languages.Free;
    DeleteIfExists(TempShowsDBF);
    if DirectoryExists(TempShowsDir) then RemoveDir(TempShowsDir);
  end;
end;

function TSourceZipBuilder.Canceled: Boolean;
begin
  Result := Assigned(FOnQueryCancel) and FOnQueryCancel();
end;

procedure TSourceZipBuilder.SetFileLists(const ASourceFiles,
  AResourceFiles: array of String);
var
  i: Integer;
begin
  SetLength(FSourceFiles, Length(ASourceFiles));
  for i := 0 to High(ASourceFiles) do FSourceFiles[i] := ASourceFiles[i];
  SetLength(FResourceFiles, Length(AResourceFiles));
  for i := 0 to High(AResourceFiles) do FResourceFiles[i] := AResourceFiles[i];
end;

procedure TSourceZipBuilder.ZipperProgress(Sender: TObject; const Pct: Double);
begin
  // The zip stops once this file is done (see ZipperStartFile).
  if Canceled then FZipper.Terminate;
  if Assigned(FOnProgress) then FOnProgress(Self, Pct);
end;

procedure TSourceZipBuilder.ZipperStartFile(Sender: TObject;
  const AFileName: String);
begin
  // Cancel, pressed while the last file was being compressed: TZipper
  // finishes no more files once terminated.
  if Canceled then
  begin
    FZipper.Terminate;
    Exit;
  end;
  if Assigned(FOnStartFile) then FOnStartFile(Self, AFileName);
end;

end.
