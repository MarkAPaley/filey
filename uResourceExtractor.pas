{ Filey - uResourceExtractor.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uResourceExtractor

   Filey carries what it needs - the bundled tools, the OpenSSL DLLs,
   cacert.pem, its documents, the seed SHOWS.DBF - in filey-src.zip, which
   is itself embedded in the executable (resource FILEY-SRC.ZIP).
   TResourceExtractor puts them on disk:

   - ExtractEmbeddedZip writes filey-src.zip into the data folder when the
     copy there isn't the one this executable carries.
   - ExtractFile / ExtractFiles bring files in the data folder up to date
     with filey-src.zip, several at once on worker threads.

   The folder and the zip are handed in, so this needs nothing from TForm1.
   While Reporting (TForm1.CheckResourceFiles, at startup), each file it
   actually extracts is announced (OnStart) and its progress reported
   (OnPercent, OnFilesDone), and ExtractedCount counts them. Outside it -
   a tool re-discovered in the middle of a rename, the Linux desktop icon -
   it stays silent: switching the user to the Progress page in the middle
   of some other operation would be worse than showing no progress at all.

   ReadFromEmbeddedZip reads one file straight out of the embedded copy,
   which always matches the running build.
============================================================================== }

unit uResourceExtractor;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Zipper, uUtils, uRunEx, uZipExtract;

type
  // AWhat is starting to be extracted: one file name, or a list of them.
  TExtractStartEvent = procedure(const AWhat: String) of object;

  TResourceExtractor = class(TComponent)
  private
    FExtractedCount: Integer;
    FFolder: String;
    // ExtractFiles' jobs (Job): each entry's name in the zip, where it
    // goes, and whether it got there. Set up before RunParallel starts and
    // only read by the workers, except that each job writes its own
    // FJobOK entry.
    FJobDisks: array of String;
    FJobNames: array of String;
    FJobOK: TBooleanArray;
    FOnFilesDone: TParallelProgress;
    FOnPercent: Zipper.TProgressEvent;
    FOnStart: TExtractStartEvent;
    FReporting: Boolean;
    FZipFileName: String;
    procedure Job(AIndex: Integer);
    procedure JobsProgress(ADone, ATotal: Integer);
    procedure Started(const AWhat: String);
  public
    // AFolder is where files go (g.OpPath); AZipFileName is filey-src.zip
    // there (g.FilePathSourceZip).
    constructor Create(AOwner: TComponent;
      const AFolder, AZipFileName: String); reintroduce;
    // From here to EndReporting, extractions are reported and counted.
    procedure BeginReporting;
    procedure EndReporting;
    // Writes the embedded AResourceName (filey-src.zip) into Folder unless
    // the copy there is already exactly it. True if it is there and
    // current afterwards. Errors are logged, not raised.
    function ExtractEmbeddedZip(const AResourceName: String): Boolean;
    // Brings AFileName in Folder up to date with the copy in the zip:
    // extracted when missing and - unless AOnlyIfMissing - replaced when it
    // isn't this build's copy (one an older build left, or damaged since;
    // see uZipExtract.IsExtractedFileCurrent). AOnlyIfMissing is for files
    // Filey itself writes to after extracting them (the seed SHOWS.DBF),
    // which must never be replaced. True if the file is there afterwards -
    // and, when checked, current. Matches
    // uDesktopIntegration.TExtractSourceFileFunc.
    function ExtractFile(const AFileName: String;
      AOnlyIfMissing: Boolean = False): Boolean;
    // ExtractFile for several files at once: Result[i] says whether
    // ANames[i] is there (and current) afterwards. The files that need
    // extracting are extracted side by side on worker threads, each with
    // its own TUnZipper, so the big ones - ffprobe.exe, mkvmerge.exe,
    // mkvpropedit.exe - decompress together instead of one after another.
    // Which ones need it is decided first, on the calling thread; that is
    // usually just a directory lookup per file, so an ordinary launch
    // reports nothing. One file alone goes through ExtractFile, keeping its
    // percentage.
    function ExtractFiles(const ANames: array of String;
      const AOnlyIfMissing: array of Boolean): TBooleanArray;
    // uToolDiscovery's AExtract (TExtractToolsEvent): the named tools.
    procedure ExtractTools(const ANames: array of String);
    property ExtractedCount: Integer read FExtractedCount;
    property Folder: String read FFolder;
    // These three are called only while Reporting, on the main thread.
    property OnFilesDone: TParallelProgress
      read FOnFilesDone write FOnFilesDone;
    property OnPercent: Zipper.TProgressEvent
      read FOnPercent write FOnPercent;
    property OnStart: TExtractStartEvent read FOnStart write FOnStart;
    property Reporting: Boolean read FReporting;
    property ZipFileName: String read FZipFileName;
  end;

// AEntryName read out of the filey-src.zip embedded in this executable,
// positioned at 0; the caller frees it. nil (and logged) if the executable
// or the zip doesn't have it.
function ReadFromEmbeddedZip(const AEntryName: String): TMemoryStream;

implementation

uses
  {$IFDEF WINDOWS}
  Windows,
  {$ENDIF}
  StrUtils, uManagedUtils;

const
  // How filey.lpi's <Resources> block names the embedded filey-src.zip:
  // Lazarus upper-cases it.
  EMBEDDED_ZIP_RESOURCE = 'FILEY-SRC.ZIP';

function ReadFromEmbeddedZip(const AEntryName: String): TMemoryStream;
var
  LRes: TSmartResourceStream;
  LUnz: TSmartUnZipper;
begin
  Result := nil;
  try
    LRes.Setup(HInstance, EMBEDDED_ZIP_RESOURCE, RT_RCDATA);
  except
    on E: EResNotFound do
    begin
      LogError('ReadFromEmbeddedZip: embedded source ' +
        EMBEDDED_ZIP_RESOURCE + ' missing', E);
      Exit;
    end;
  end;
  Result := LUnz.QuickExtractToStream(LRes.Value, EMBEDDED_ZIP_RESOURCE,
    AEntryName);
  if Assigned(Result) then Result.Position := 0;
end;

constructor TResourceExtractor.Create(AOwner: TComponent;
  const AFolder, AZipFileName: String);
begin
  inherited Create(AOwner);
  FFolder := AFolder;
  FZipFileName := AZipFileName;
end;

procedure TResourceExtractor.BeginReporting;
begin
  FExtractedCount := 0;
  FReporting := True;
end;

procedure TResourceExtractor.EndReporting;
begin
  FReporting := False;
end;

function TResourceExtractor.ExtractEmbeddedZip(
  const AResourceName: String): Boolean;
var
  s: TSmartResourceStream;
  sDiskName, sLookupName, sTempName: String;

// True if sDiskName already holds exactly the embedded archive. One that
// can't be read counts as stale, so it gets rewritten.
  function DiskCopyIsCurrent: Boolean;
  var
    fs: TSmartFileStream;
  begin
    Result := False;
    if not FileExists(sDiskName) then Exit;
    try
      fs.Setup(sDiskName, fmOpenRead or fmShareDenyWrite);
      Result := SameZipArchive(s.Value, fs.Value);
    except
      on E: Exception do
      begin
        if IsProgrammingError(E) then raise;
        LogError(sb(['ExtractEmbeddedZip: could not compare "',
          sDiskName, '" with the embedded archive']), E);
      end;
    end;
  end; // fs is closed here

  // Copies the embedded archive to sTempName. Nested so that fs - and with
  // it sTempName - is closed before the caller renames it.
  procedure WriteTempCopy;
  var
    fs: TSmartFileStream;
  begin
    fs.Setup(sTempName, fmCreate);
    s.Value.Position := 0;
    // During startup this is the single biggest copy Filey makes - the
    // archive carries ffprobe.exe, mkvmerge.exe and mkvpropedit.exe - so it
    // gets the same name-and-percentage treatment as every file later
    // extracted from it. Started comes after s.Setup, so a missing resource
    // never announces anything.
    if FReporting then
    begin
      Started(AResourceName);
      CopyStreamWithProgress(s.Value, fs.Value, FOnPercent, Self);
    end
    else
      fs.Value.CopyFrom(s.Value, s.Value.Size);
  end;

begin
  if AResourceName.IsBlank then Exit(False);
  // Deliberately a direct path in Folder, NOT FileSearch. FileSearch's
  // sfoImplicitCurrentDir flag ALWAYS checks the process's current working
  // directory first, ahead of (and regardless of) the DirList passed in -
  // so if Filey is ever launched from a directory that happens to also
  // contain a "filey-src.zip" (e.g. the project/build directory during
  // development), FileSearch reports a false-positive match from CWD and
  // the real copy in Folder is never checked, let alone populated. That
  // silently skipped the real extraction and left g.FilePathSourceZip
  // pointing at a file that was never actually written - the root cause of
  // every downstream "from ''" extraction failure, independent of and in
  // addition to the resource-name-casing issue fixed below. The on-disk
  // name is the one g.FilePathSourceZip uses (the name as passed in), not
  // sLookupName, the UPPERCASE resource-lookup name.
  sDiskName := CombinePath(FFolder, AResourceName);
  sTempName := sDiskName + '.part';
  // The embedded RT_RCDATA resource itself, in contrast, is registered
  // under UpperCase(filename) - that's what Lazarus's own <Resources>
  // block in filey.lpi ("FILEY-SRC.ZIP") compiles into filey.res, which is
  // what {$R *.res} in filey.lpr actually links in. Looking this up with
  // the lowercased name (as before) silently failed to find the resource
  // on this platform.
  sLookupName := UpperCase(AResourceName);
  // TResourceStream.Create (inside s.Setup) raises if sLookupName isn't
  // found as an RT_RCDATA resource in this executable. That used to
  // propagate uncaught up through the TForm1 constructor chain; under Wine,
  // g.FilePathSourceZip ended up empty in the field (mkvmerge.exe
  // extraction failing with 'from "" to ...') because the resource was
  // looked up as lowercase "filey-src.zip" - a name it simply isn't
  // registered under, on every platform. Fixed by looking it up under
  // UpperCase(AResourceName). Catching and logging here still turns a
  // failure into a recoverable, diagnosable one, e.g. if a future rename of
  // the embedded resource reintroduces a mismatch.
  Result := False;
  try
    s.Setup(HInstance, sLookupName, RT_RCDATA);
    // Opened first because it is what the copy on disk is compared with.
    if DiskCopyIsCurrent then Exit(True);
    // Written beside it and then moved over it, so an interrupted copy
    // never leaves a truncated archive behind.
    DeleteIfExists(sTempName); // left over from an interrupted run
    WriteTempCopy;
    if not MoveFileOver(sTempName, sDiskName) then
      raise Exception.Create(sb(['could not replace "', sDiskName,
        '" (in use?)']));
    if FReporting then Inc(FExtractedCount);
    Result := True;
    if IsDebugBuild then
      DebugLog(sb(['ExtractEmbeddedZip: extracted "', AResourceName,
        '" (looked up as "', sLookupName, '") to "', sDiskName,
        '", ', s.Value.Size, ' bytes']));
  except
    on E: Exception do
    begin
      if IsProgrammingError(E) then raise;
      Result := False;
      DeleteIfExists(sTempName);
      LogError(sb(['ExtractEmbeddedZip: could not extract "',
        AResourceName, '" (looked up as "', sLookupName,
        '") from this executable''s embedded RT_RCDATA resources - ',
        IfThen(FileExists(sDiskName),
        'the copy already in OpPath is used this run.',
        'g.FilePathSourceZip and everything extracted from it will be ' +
        'unavailable this run.')]), E);
    end;
  end;
end;

function TResourceExtractor.ExtractFile(const AFileName: String;
  AOnlyIfMissing: Boolean): Boolean;
var
  DiskFileName, EntryName: String;
  Progress: Zipper.TProgressEvent;
begin
  DiskFileName := CombinePath(FFolder, AFileName);
  // Usually AFileName itself; the OpenSSL DLLs come from this CPU's entry.
  EntryName := SourceZipEntryName(AFileName);
  // Already there (and current): nothing to extract, so nothing to show.
  if AOnlyIfMissing then
  begin
    if FileExists(DiskFileName) then Exit(True);
  end
  else if IsExtractedFileCurrent(FZipFileName, EntryName, DiskFileName) then
    Exit(True);
  Progress := nil;
  if FReporting then
  begin
    Started(AFileName);
    Progress := FOnPercent;
  end;
  Result := ReplaceFromZip(FZipFileName, EntryName, DiskFileName, Progress);
  if Result and FReporting then Inc(FExtractedCount);
end;

function TResourceExtractor.ExtractFiles(const ANames: array of String;
  const AOnlyIfMissing: array of Boolean): TBooleanArray;
var
  bCurrent, bOnlyIfMissing: Boolean;
  i, iJob: Integer;
  Todo: TIntegerArray;
  sDisk, sNames: String;
begin
  Result := nil;
  SetLength(Result, Length(ANames));
  Todo := nil;
  for i := 0 to High(ANames) do
  begin
    bOnlyIfMissing := (i <= High(AOnlyIfMissing)) and AOnlyIfMissing[i];
    sDisk := CombinePath(FFolder, ANames[i]);
    if bOnlyIfMissing then bCurrent := FileExists(sDisk)
    else
      bCurrent := IsExtractedFileCurrent(FZipFileName,
        SourceZipEntryName(ANames[i]), sDisk);
    Result[i] := bCurrent;
    if not bCurrent then
    begin
      SetLength(Todo, Length(Todo) + 1);
      Todo[High(Todo)] := i;
    end;
  end;
  if Length(Todo) = 0 then Exit;
  if Length(Todo) = 1 then
  begin
    i := Todo[0];
    Result[i] := ExtractFile(ANames[i], (i <= High(AOnlyIfMissing)) and
      AOnlyIfMissing[i]);
    Exit;
  end;
  FJobNames := nil;
  FJobDisks := nil;
  FJobOK := nil;
  SetLength(FJobNames, Length(Todo));
  SetLength(FJobDisks, Length(Todo));
  SetLength(FJobOK, Length(Todo));
  sNames := '';
  for iJob := 0 to High(Todo) do
  begin
    // FJobNames holds zip entry names, FJobDisks the files they become
    // (the same name, bar this CPU's OpenSSL DLLs).
    FJobNames[iJob] := SourceZipEntryName(ANames[Todo[iJob]]);
    FJobDisks[iJob] := CombinePath(FFolder, ANames[Todo[iJob]]);
    sNames := sb([sNames, IfThen(sNames.IsEmpty, '', ', '),
      ANames[Todo[iJob]]]);
  end;
  if FReporting then Started(sNames);
  try
    RunParallel(Length(Todo), @Job, ParallelThreadCount(4), @JobsProgress);
    for iJob := 0 to High(Todo) do
    begin
      Result[Todo[iJob]] := FJobOK[iJob];
      if FJobOK[iJob] and FReporting then Inc(FExtractedCount);
    end;
  finally
    FJobNames := nil;
    FJobDisks := nil;
    FJobOK := nil;
  end;
end;

procedure TResourceExtractor.ExtractTools(const ANames: array of String);
begin
  ExtractFiles(ANames, []);
end;

// One ExtractFiles file, on a worker thread. ReplaceFromZip touches nothing
// but its own files, the zip (read-only, through its own TUnZipper) and
// extracted-files.txt (locked - see uUtils.ManifestLock).
procedure TResourceExtractor.Job(AIndex: Integer);
begin
  FJobOK[AIndex] := ReplaceFromZip(FZipFileName, FJobNames[AIndex],
    FJobDisks[AIndex], nil);
end;

// ExtractFiles' progress: files finished, of how many.
procedure TResourceExtractor.JobsProgress(ADone, ATotal: Integer);
begin
  if FReporting and Assigned(FOnFilesDone) then FOnFilesDone(ADone, ATotal);
end;

procedure TResourceExtractor.Started(const AWhat: String);
begin
  if Assigned(FOnStart) then FOnStart(AWhat);
end;

end.
