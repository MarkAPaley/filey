{ Filey - uZipExtract.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uZipExtract

   Taking files out of filey-src.zip and keeping them current: extracting
   an entry by way of a temporary file (ReplaceFromZip, MoveFileOver),
   telling whether a file on disk is still exactly its entry
   (IsExtractedFileCurrent, with OpPath's extracted-files.txt as a cache
   of what was already checked), comparing two zips cheaply
   (SameZipArchive), and putting back the OpenSSL DLLs on Windows
   (EnsureOpenSSLDllsPresent). TResourceExtractor is built on these.

   Moved out of uUtils, which uResourceExtractor, uMain and uBrowserTab
   used for them alone. Tested in tests/tcResourceExtractor.pas.
============================================================================== }

unit uZipExtract;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Zipper;

// Copies the rest of ASource (from its current Position) into ADest in 1 MB
// chunks, raising AOnProgress (0..100) each time the whole-number percentage
// changes. Returns the number of bytes copied. Meant for multi-megabyte
// copies worth showing on a progress bar; a plain CopyFrom is simpler for
// anything small.
function CopyStreamWithProgress(aSource, aDest: TStream;
  AOnProgress: Zipper.TProgressEvent; ASender: TObject = nil): int64;

// Guarantees CRYPTO_DLL_NAME and SSL_DLL_NAME exist on disk in OpPath before
// any caller (uMain.pas/uManagedUtils.pas) invokes InitSSLInterface. A
// no-op on non-Windows platforms, where those DLLs are neither needed nor
// shipped.

// Both DLLs live inside the embedded '<Application.Title>-src.zip'
// resource (RT_RCDATA), the same source archive CheckResourceFiles/
// TResourceExtractor.ExtractEmbeddedZip already unpacks to OpPath on first run. If
// either DLL is missing - e.g. deleted after startup, or this is somehow
// reached before CheckResourceFiles has run - this re-extracts that
// archive resource (if it isn't already sitting in OpPath) and pulls both
// DLLs out of it, then re-checks. uManagedUtils (TSmartHTTP.Heal), which
// can't use this unit, reaches it through uBaseUtils.EnsureOpenSSLDllsHook,
// set in this unit's initialization.

// Returns True if both DLLs are present on disk by the time this
// returns (whether they already were, or were just extracted); False if
// at least one is still missing afterward. Never raises.
function EnsureOpenSSLDllsPresent: Boolean;

// True if ADiskFileName holds exactly the AArchiveFileName entry of
// AZipFileName: same size and CRC-32. A missing, stale or damaged copy// gives False. Usually costs no more than a directory lookup: a file
// already checked (or extracted) and untouched since is recognised by the
// size and timestamp recorded for it in OpPath's extracted-files.txt;
// anything else is read once in full to compute its CRC-32. With no zip,
// or no such entry in it, there is nothing to compare against, so an
// existing ADiskFileName counts as current.
function IsExtractedFileCurrent(
  const AZipFileName, AArchiveFileName, ADiskFileName: String): Boolean;

// The filey-src.zip entry that the file ADiskName (a bare name, as it is
// called in OpPath) is extracted from. Every file is now stored under its
// own name - the OpenSSL 1.0 DLLs, which had one name for both CPUs, were
// stored as *-i386.dll for the 32-bit pair - so this is ADiskName.
function SourceZipEntryName(const ADiskName: String): String;

// Moves ASourceFileName onto ADestFileName, replacing it. False, with both
// files left as they were, if ADestFileName can't be replaced - on
// Windows, an .exe that is running or a .dll that is loaded, by this or
// another copy of the program.
function MoveFileOver(const ASourceFileName, ADestFileName: String): Boolean;

// True if AFileName is a file an earlier filey wrote by mistake: before
// 3.1.0.800, ExtractManifestFileName returned no path at all, so each
// extracted-files.txt entry was saved as a one-line file named after its
// CRC-32 (e.g. "8DE146F7") in whatever the current directory was. Only a
// file that is exactly that - an 8-hex-digit name, small, holding one
// "<path>=<the same 8 hex digits>,<size>,<timestamp>" line - counts.
function IsStrayManifestFile(const AFileName: String): Boolean;

// Extracts AArchiveFileName from AZipFileName to ADiskFileName, replacing
// whatever is there, by way of a temporary file beside it: a failed or
// interrupted extraction never leaves a half-written ADiskFileName, and
// one that can't be replaced (see MoveFileOver) stays as it was. Logs
// failures. AOnProgress as for ExtractFileFromZip.
function ReplaceFromZip(const AZipFileName, AArchiveFileName,
  ADiskFileName: String; AOnProgress: Zipper.TProgressEvent = nil): Boolean;

// True if AZip1 and AZip2 are the same zip archive: the same size and a
// byte-identical central directory, which lists every entry's name, size,
// date and CRC-32 - so the compressed data itself is never read. Streams
// that don't look like zip archives are compared in full.
function SameZipArchive(AZip1, AZip2: TStream): Boolean;

implementation

uses
  {$IFDEF WINDOWS}Windows,{$ENDIF}
  crc, FileUtil, Forms, LazFileUtils, LazUTF8, Math, uBaseUtils,
  uManagedUtils, uUtils;

var
  // Serializes ReadManifestEntry and WriteManifestEntry: each reads
  // extracted-files.txt and WriteManifestEntry writes it back whole, so two
  // extractions running at once (RunParallel) would otherwise lose one
  // another's entries.
  ManifestLock: System.TRTLCriticalSection;

// Used above its body.
function ExtractFileFromZip(const AZipFileName, AArchiveFileName,
  ADiskFileName: String; AOnProgress: Zipper.TProgressEvent = nil): Boolean;
  forward;

type

  // The in-memory buffer TZipStreamRelay hands TUnZipper for each entry.
  // Besides holding the decompressed bytes, it reports through FOnProgress
  // how far through the entry's own uncompressed size (from the zip's
  // central directory) decompression has got. Measured here rather than via
  // TUnZipper.OnProgress so the percentage means the same thing for stored
  // and deflated entries alike, whatever a given FPC release's unzipper
  // reports on its own. With no FOnProgress it is just a TMemoryStream that
  // allocates its full size up front.
  TProgressMemoryStream = class(TMemoryStream)
  private
    FExpectedSize: int64;
    FLastPct: Integer;
    FOnProgress: Zipper.TProgressEvent;
    FSender: TObject;
  public
    constructor Create(AExpectedSize: int64;
      AOnProgress: Zipper.TProgressEvent; ASender: TObject);
    function Write(const Buffer; Count: LongInt): LongInt; override;
  end;

  // TZipStreamRelay exists for exactly one reason: TUnZipper.OnCreateStream
  // / OnDoneStream are "of object" events, so they must be bound to a class
  // instance - they can't be the bare forward-declared procedures the rest
  // of this unit uses. This is an ordinary class with an ordinary
  // constructor/destructor (not an Initialize/Finalize RAII record), so it
  // doesn't run afoul of this unit's "no RAII types" rule; it's kept out of
  // the interface section entirely so it never becomes part of this unit's
  // public surface. One instance handles exactly one UnZipFiles call
  // (constructed, attached, used and freed by ExtractFileFromZip) and is
  // not meant to be reused across calls.
  TZipStreamRelay = class
  private
    FDiskFileName: String;
    FOnProgress: Zipper.TProgressEvent; // optional
    procedure DoCreateStream(Sender: TObject; var AStream: TStream;
      AItem: TFullZipFileEntry);
    procedure DoDoneStream(Sender: TObject; var AStream: TStream;
      AItem: TFullZipFileEntry);

  public
    constructor CreateForDisk(const ADiskFileName: String;
      AOnProgress: Zipper.TProgressEvent = nil);
    procedure Attach(AUnZipper: TUnZipper);
  end;

constructor TZipStreamRelay.CreateForDisk(const ADiskFileName: String;
  AOnProgress: Zipper.TProgressEvent);
begin
  inherited Create;
  FDiskFileName := ADiskFileName;
  FOnProgress := AOnProgress;
end;

procedure TZipStreamRelay.Attach(AUnZipper: TUnZipper);
begin
  AUnZipper.OnCreateStream := @DoCreateStream;
  AUnZipper.OnDoneStream := @DoDoneStream;
end;

// Always hands TUnZipper an in-memory buffer for the entry currently being
// decompressed. DoDoneStream is the matching teardown, and the only place
// this stream is ever freed - TUnZipper does not own or free it itself.
procedure TZipStreamRelay.DoCreateStream(Sender: TObject;
  var AStream: TStream; AItem: TFullZipFileEntry);
begin
  AStream := TProgressMemoryStream.Create(AItem.Size, FOnProgress, Sender);
end;

constructor TProgressMemoryStream.Create(AExpectedSize: int64;
  AOnProgress: Zipper.TProgressEvent; ASender: TObject);
begin
  inherited Create;
  FExpectedSize := AExpectedSize;
  FOnProgress := AOnProgress;
  FSender := ASender;
  FLastPct := -1;
  // One allocation up front instead of repeated grow-and-copy while a
  // multi-megabyte entry (ffprobe.exe, mkvmerge.exe) streams in.
  if (AExpectedSize > 0) and (AExpectedSize <= High(PtrInt)) then
    Capacity := PtrInt(AExpectedSize);
end;

function TProgressMemoryStream.Write(const Buffer; Count: LongInt): LongInt;
var Pct: Integer;
begin
  Result := inherited Write(Buffer, Count);
  if (not Assigned(FOnProgress)) or (FExpectedSize <= 0) then Exit;
  Pct := integer(Min(int64(100), (Position * 100) div FExpectedSize));
  if Pct = FLastPct then Exit;
  FLastPct := Pct;
  FOnProgress(FSender, Pct);
end;

procedure TZipStreamRelay.DoDoneStream(Sender: TObject;
  var AStream: TStream; AItem: TFullZipFileEntry);
begin
  try
    AStream.Position := 0;
    with TFileStream.Create(FDiskFileName, fmCreate) do try
      CopyFrom(AStream, AStream.Size);
    finally
      Free;
    end;
    DebugLog('Unzipped OK: ' + AItem.ArchiveFileName);
  finally
    // AStream was created in DoCreateStream (TMemoryStream.Create) above;
    // TUnZipper does not own or free it, so we must free it here.
    AStream.Free;
  end;
end;

function CopyStreamWithProgress(aSource, aDest: TStream;
  AOnProgress: Zipper.TProgressEvent; ASender: TObject): int64;
const
  CHUNK_SIZE = 1024 * 1024;
var
  Buffer: TBytes;
  Chunk: LongInt;
  LastPct, Pct: Integer;
  Total: int64;
begin
  Result := 0;
  Total := aSource.Size - aSource.Position;
  if Total <= 0 then Exit;
  SetLength(Buffer, integer(Min(int64(CHUNK_SIZE), Total)));
  LastPct := -1;
  while Result < Total do
  begin
    Chunk := longint(Min(int64(Length(Buffer)), Total - Result));
    aSource.ReadBuffer(Buffer[0], Chunk);
    aDest.WriteBuffer(Buffer[0], Chunk);
    Inc(Result, Chunk);
    if not Assigned(AOnProgress) then Continue;
    Pct := integer((Result * 100) div Total);
    if Pct = LastPct then Continue;
    LastPct := Pct;
    AOnProgress(ASender, Pct);
  end;
end;

  // =============================================================================
  // KEEPING EXTRACTED FILES CURRENT
  // =============================================================================
  {$REGION 'Extracted-file freshness'}
const
  // One line per file ExtractFromZipIfStale/ReplaceFromZip has verified or
  // extracted: "<disk path>=<entry CRC-32>,<size>,<timestamp>", as they
  // were at that moment. Only a cache: without it (deleted, unreadable)
  // each file is just read once more to recheck its CRC-32.
  EXTRACT_MANIFEST_NAME = 'extracted-files.txt';

function ExtractManifestFileName: String;
begin
  // The assignment below was once joined onto the end of the comment line
  // above it, so it never ran: Result came back holding whatever the
  // caller's temporary happened to contain - in WriteManifestEntry, the
  // IntToHex CRC just built - and each entry was saved as a stray file
  // named after its CRC, in the current directory (see IsStrayManifestFile).
  // With no OpPath there is nowhere it belongs, so '' (callers skip it)
  // rather than a relative name.
  if OpPath = '' then Exit('');
  // OpPath is a UnicodeString; UTF8Encode says how to make it a String,
  // rather than leaving that to the default code page.
  Result := CombinePath(UTF8Encode(OpPath), EXTRACT_MANIFEST_NAME);
end;

// Size and last-write timestamp of AFileName, from a single directory
// lookup. The timestamp is only ever compared with another read the same
// way, never converted. On Windows it is local time, so a daylight-saving
// change makes it differ; that costs one CRC-32 recheck in
// IsExtractedFileCurrent, not a re-extraction. Its resolution is 1 second
// (2 on FAT drives), so a same-size rewrite by some other program within
// that second of Filey's last check would go unnoticed - until the file's
// timestamp next moves.
function FileSizeAndStamp(const AFileName: String;
  out ASize, AStamp: int64): Boolean;
var
  Info: TUnicodeSearchRec;
begin
  ASize := -1;
  AStamp := -1;
  Info := Default(TUnicodeSearchRec);
  Result := (SysUtils.FindFirst(UTF8Decode(AFileName), faAnyFile, Info) =
    0) and ((Info.Attr and faDirectory) = 0);
  if Result then
  begin
    ASize := Info.Size;
    AStamp := Info.Time;
  end;
  SysUtils.FindClose(Info);
end;

// CRC-32 of AFileName's contents - the same checksum a zip records for
// each entry.
function FileCRC32(const AFileName: String; out ACRC: longword): Boolean;
const
  CHUNK_SIZE = 1024 * 1024;
var
  Buffer: TBytes;
  fs: TSmartFileStream;
  n: LongInt;
begin
  Result := False;
  ACRC := 0;
  try
    fs.Setup(AFileName, fmOpenRead or fmShareDenyWrite);
    SetLength(Buffer, CHUNK_SIZE);
    ACRC := crc.crc32(0, nil, 0);
    repeat
      n := fs.Value.Read(Buffer[0], CHUNK_SIZE);
      if n > 0 then ACRC := crc.crc32(ACRC, @Buffer[0], n);
    until n <= 0;
    Result := True;
  except
    on E: Exception do LogError('FileCRC32: could not read ' + AFileName, E);
  end;
end;

// CRC-32 and uncompressed size of AArchiveFileName inside AZipFileName,
// from the zip's central directory. Names are matched the way
// TUnZipper.UnZipFiles matches them: ignoring case.
function ZipEntryInfo(const AZipFileName, AArchiveFileName: String;
  out ACRC: longword; out ASize: int64): Boolean;
var
  Entry: TFullZipFileEntry;
  i: Integer;
  uz: TSmartUnZipper;
begin
  Result := False;
  ACRC := 0;
  ASize := -1;
  if (AZipFileName = '') or not FileExists(AZipFileName) then Exit;
  try
    uz.Value.FileName := AZipFileName;
    uz.Value.Examine;
    for i := 0 to uz.Value.Entries.Count - 1 do
    begin
      Entry := uz.Value.Entries.FullEntries[i];
      if UTF8CompareText(Entry.ArchiveFileName, AArchiveFileName) = 0 then
      begin
        ACRC := Entry.crc32;
        ASize := Entry.Size;
        Exit(True);
      end;
    end;
  except
    on E: Exception do LogError('ZipEntryInfo: could not read ' +
        AZipFileName, E);
  end;
end;

// The manifest entry for ADiskFileName (see EXTRACT_MANIFEST_NAME), if any.
function ReadManifestEntry(const ADiskFileName: String;
  out ACRC: longword; out ASize, AStamp: int64): Boolean;
var
  Parts: TStringArray;
  sManifest: String;
  SL: TSmartStrings;
begin
  Result := False;
  ACRC := 0;
  ASize := -1;
  AStamp := -1;
  sManifest := ExtractManifestFileName;
  // An '=' would split the key, so such a path is simply never cached.
  if (sManifest = '') or (Pos('=', ADiskFileName) > 0) then Exit;
  System.EnterCriticalSection(ManifestLock);
  try
    if not FileExists(sManifest) then Exit;
    try
      SL.Value.CaseSensitive := True; // Linux paths are
      SL.Value.LoadFromFile(sManifest);
      Parts := SL.Value.Values[ADiskFileName].Split([',']);
      Result := (Length(Parts) = 3) and
        TryStrToDWord('$' + Parts[0], ACRC) and
        TryStrToInt64(Parts[1], ASize) and TryStrToInt64(Parts[2], AStamp);
    except
      on E: Exception do DebugLog('ReadManifestEntry: could not read ' +
          sManifest + ': ' + E.Message);
    end;
  finally
    System.LeaveCriticalSection(ManifestLock);
  end;
end;

// Records that ADiskFileName, as it is right now, is the zip entry whose
// CRC-32 is ACRC.
procedure WriteManifestEntry(const ADiskFileName: String; ACRC: longword);
var
  DiskSize, DiskStamp: int64;
  sManifest: String;
  SL: TSmartStrings;
begin
  if Pos('=', ADiskFileName) > 0 then Exit;
  // Fetched once, into a variable of its own, so it is computed exactly
  // once per call.
  sManifest := ExtractManifestFileName;
  if sManifest = '' then Exit;
  if not FileSizeAndStamp(ADiskFileName, DiskSize, DiskStamp) then Exit;
  System.EnterCriticalSection(ManifestLock);
  try
    try
      SL.Value.CaseSensitive := True;
      if FileExists(sManifest) then SL.Value.LoadFromFile(sManifest);
      SL.Value.Values[ADiskFileName] :=
        sb([IntToHex(ACRC, 8), ',', DiskSize, ',', DiskStamp]);
      SL.Value.SaveToFile(sManifest);
    except
      // Only a cache, so no error.log entry: the cost of failing is one
      // extra CRC-32 check next time.
      on E: Exception do DebugLog('WriteManifestEntry: could not update ' +
          sManifest + ': ' + E.Message);
    end;
  finally
    System.LeaveCriticalSection(ManifestLock);
  end;
end;

function IsStrayManifestFile(const AFileName: String): Boolean;
const
  // A real line is a path plus about 30 characters; this leaves room for a
  // long path while ruling out anything that is plainly something else.
  MAX_STRAY_SIZE = 4096;
var
  i: Integer;
  Parts: TStringArray;
  sLine, sName: String;
  DiskSize, DiskStamp: int64;
  SL: TSmartStrings;
begin
  Result := False;
  sName := ExtractFileName(AFileName);
  if Length(sName) <> 8 then Exit;
  for i := 1 to 8 do
    if not (sName[i] in ['0'..'9', 'A'..'F']) then Exit;
  if not FileSizeAndStamp(AFileName, DiskSize, DiskStamp) then Exit;
  if (DiskSize <= 0) or (DiskSize > MAX_STRAY_SIZE) then Exit;
  try
    SL.Value.LoadFromFile(AFileName);
  except
    Exit;
  end;
  // Exactly one non-blank line (SaveToFile adds a line ending).
  sLine := '';
  for i := 0 to SL.Value.Count - 1 do
    if Trim(SL.Value[i]) <> '' then
    begin
      if sLine <> '' then Exit;
      sLine := SL.Value[i];
    end;
  // "<path>=<CRC>,<size>,<timestamp>": the part after the LAST '=' (a path
  // never holds one - WriteManifestEntry refuses those), its CRC the very
  // name of the file, and two whole numbers.
  i := LastDelimiter('=', sLine);
  if i <= 1 then Exit;
  Parts := Copy(sLine, i + 1, MaxInt).Split([',']);
  Result := (Length(Parts) = 3) and (Parts[0] = sName) and
    TryStrToInt64(Parts[1], DiskSize) and TryStrToInt64(Parts[2], DiskStamp);
end;

// True if AStream1 and AStream2 hold the same ACount bytes from AStart on.
function SameStreamRange(AStream1, AStream2: TStream;
  AStart, ACount: int64): Boolean;
const
  CHUNK_SIZE = 64 * 1024;
var
  Buffer1, Buffer2: TBytes;
  n: Integer;
begin
  Result := True;
  SetLength(Buffer1, CHUNK_SIZE);
  SetLength(Buffer2, CHUNK_SIZE);
  AStream1.Position := AStart;
  AStream2.Position := AStart;
  while ACount > 0 do
  begin
    n := integer(Min(int64(CHUNK_SIZE), ACount));
    AStream1.ReadBuffer(Buffer1[0], n);
    AStream2.ReadBuffer(Buffer2[0], n);
    if not CompareMem(@Buffer1[0], @Buffer2[0], n) then Exit(False);
    Dec(ACount, n);
  end;
end;

function IsExtractedFileCurrent(
  const AZipFileName, AArchiveFileName, ADiskFileName: String): Boolean;
var
  DiskCRC, EntryCRC, KnownCRC: longword;
  DiskSize, DiskStamp, EntrySize, KnownSize, KnownStamp: int64;
begin
  if not FileSizeAndStamp(ADiskFileName, DiskSize, DiskStamp) then
    Exit(False); // missing
  if not ZipEntryInfo(AZipFileName, AArchiveFileName, EntryCRC,
    EntrySize) then
    Exit(True); // nothing to compare against: keep what is there
  if DiskSize <> EntrySize then Exit(False);
  // The quick way: this exact file (same size and timestamp) was already
  // found to be the entry with this CRC-32.
  if ReadManifestEntry(ADiskFileName, KnownCRC, KnownSize, KnownStamp) and
    (KnownCRC = EntryCRC) and (KnownSize = DiskSize) and
    (KnownStamp = DiskStamp) then Exit(True);
  // The sure way, once; recorded so that next time is the quick way.
  Result := FileCRC32(ADiskFileName, DiskCRC) and (DiskCRC = EntryCRC);
  if Result then WriteManifestEntry(ADiskFileName, EntryCRC);
end;

function SourceZipEntryName(const ADiskName: String): String;
begin
  Result := ADiskName;
end;

function MoveFileOver(const ASourceFileName, ADestFileName: String): Boolean;
begin
  {$IFDEF UNIX}
  // rename() replaces ADestFileName in one step, even while it is in use.
  Result := RenameFile(ASourceFileName, ADestFileName);
  {$ELSE}
  // RenameFile (MoveFile) won't overwrite on Windows, and DeleteFile fails
  // on a running .exe or a loaded .dll - which leaves that one in place.
  // SysUtils': the Windows unit's DeleteFile takes a PChar.
  if FileExists(ADestFileName) and not SysUtils.DeleteFile(ADestFileName) then
    Exit(False);
  Result := RenameFile(ASourceFileName, ADestFileName);
  {$ENDIF}
end;

function ReplaceFromZip(const AZipFileName, AArchiveFileName,
  ADiskFileName: String; AOnProgress: Zipper.TProgressEvent): Boolean;
var
  EntryCRC: longword;
  EntrySize: int64;
  sTemp: String;
begin
  Result := False;
  // Beside the target, so the final move is a rename on the same volume.
  sTemp := ADiskFileName + '.part';
  try
    DeleteIfExists(sTemp); // left over from an interrupted run
    // TUnZipper checks each entry's CRC-32 as it decompresses, raising on a
    // mismatch, so a file that gets as far as MoveFileOver is intact.
    if not ExtractFileFromZip(AZipFileName, AArchiveFileName,
      sTemp, AOnProgress) then
      LogError(sb(['ReplaceFromZip: "', AArchiveFileName,
        '" could not be extracted from "', AZipFileName, '"']))
    else if not MoveFileOver(sTemp, ADiskFileName) then
      LogError(sb(['ReplaceFromZip: could not replace "', ADiskFileName,
        '" (in use?) - the copy already there stays for now']))
    else
    begin
      if ZipEntryInfo(AZipFileName, AArchiveFileName, EntryCRC, EntrySize) then
        WriteManifestEntry(ADiskFileName, EntryCRC);
      Result := True;
    end;
  except
    on E: Exception do LogError(
        sb(['ReplaceFromZip: failed to extract "', AArchiveFileName,
        '" from "', AZipFileName, '" to "', ADiskFileName, '"']), E);
  end;
  DeleteIfExists(sTemp);
end;

function SameZipArchive(AZip1, AZip2: TStream): Boolean;
const
  EOCD_SIGNATURE = $06054B50; // "PK"#5#6: end of central directory record
  EOCD_SIZE = 22; // that record, without its trailing comment
  MAX_COMMENT_SIZE = $FFFF;
var
  DirOffset, Signature: longword;
  DirStart, Size, TailStart: int64;
  i, TailLen: Integer;
  Tail: TBytes;
begin
  Result := False;
  if not (Assigned(AZip1) and Assigned(AZip2)) then Exit;
  Size := AZip1.Size;
  if Size <> AZip2.Size then Exit;
  // Where the central directory starts, from the end-of-central-directory
  // record: normally the last 22 bytes, further back if the zip has a
  // comment. Not found (or a Zip64 archive, which keeps the offset
  // elsewhere): DirStart stays 0 and the whole of both is compared.
  DirStart := 0;
  if Size >= EOCD_SIZE then
  begin
    TailLen := integer(Min(Size, int64(EOCD_SIZE + MAX_COMMENT_SIZE)));
    TailStart := Size - TailLen;
    SetLength(Tail, TailLen);
    AZip1.Position := TailStart;
    AZip1.ReadBuffer(Tail[0], TailLen);
    for i := TailLen - EOCD_SIZE downto 0 do
    begin
      Move(Tail[i], Signature, SizeOf(Signature));
      if LEtoN(Signature) <> EOCD_SIGNATURE then Continue;
      Move(Tail[i + 16], DirOffset, SizeOf(DirOffset));
      DirOffset := LEtoN(DirOffset);
      if (DirOffset <> $FFFFFFFF) and (int64(DirOffset) <= TailStart + i) then
        DirStart := DirOffset;
      Break;
    end;
  end;
  Result := SameStreamRange(AZip1, AZip2, DirStart, Size - DirStart);
end;
{$ENDREGION}

function ExtractFileFromZip(const AZipFileName, AArchiveFileName,
  ADiskFileName: String; AOnProgress: Zipper.TProgressEvent): Boolean;
var
  Relay: TZipStreamRelay;
  SL: TSmartStrings;
  uz: TSmartUnZipper;
begin
  Relay := TZipStreamRelay.CreateForDisk(ADiskFileName, AOnProgress);
  try
    uz.Value.FileName := AZipFileName;
    Relay.Attach(uz.Value);
    SL.Value.Add(AArchiveFileName);
    uz.Value.UnZipFiles(SL.Value);
    Result := FileExists(ADiskFileName);
  finally
    Relay.Free;
  end;
end;

function ExtractFromZipIfNotFound(
  const AZipFileName, AArchiveFileName, ADiskFileName: String;
  AOnProgress: Zipper.TProgressEvent = nil): Boolean;
begin
  if FileExists(ADiskFileName) then Exit(True);
  try
    Result := ExtractFileFromZip(AZipFileName, AArchiveFileName,
      ADiskFileName, AOnProgress);
    if not Result then LogError(
        sb(['ExtractFromZipIfNotFound: ExtractFileFromZip returned ',
        'False for "', AArchiveFileName, '" from "',
        AZipFileName, '" to "', ADiskFileName, '"']));
  except
    on E: Exception do
    begin
      LogError(sb(['ExtractFromZipIfNotFound: failed to extract "',
        AArchiveFileName, '" from "', AZipFileName, '" to "',
        ADiskFileName, '"']), E);
      Result := False;
    end;
  end;
end;

function EnsureOpenSSLDllsPresent: Boolean;
var
  SourceZipFileName, DiskCrypto, DiskSSL: String;
  ResStream: TSmartResourceStream;
  FileStream: TSmartFileStream;
begin
  {$IFNDEF WINDOWS}
  // Not needed/shipped on non-Windows platforms.
  Exit(True);
  {$ELSE}
  DiskCrypto := CombinePath(OpPath, CRYPTO_DLL_NAME);
  DiskSSL := CombinePath(OpPath, SSL_DLL_NAME);
  Result := FileExists(DiskCrypto) and FileExists(DiskSSL);
  if Result then Exit;
  DebugLog('EnsureOpenSSLDllsPresent: one or both of "' +
    DiskCrypto + '"/"' + DiskSSL + '" missing, attempting extraction');
  try
    // Make sure the embedded source archive itself is on disk in OpPath
    // before trying to pull individual files out of it - mirrors
    // TResourceExtractor.ExtractEmbeddedZip (RT_RCDATA resource -> disk),
    // duplicated here (rather than called) because uResourceExtractor
    // uses this unit.
    SourceZipFileName := lowercase(sb([Application.Title, '-src.zip']));
    // Direct FileExists against OpPath, not FileSearch: FileSearch's
    // sfoImplicitCurrentDir flag always checks the process's current
    // working directory first, regardless of the DirList passed in, so it
    // can report a false-positive match from CWD (e.g. a dev/build
    // directory that happens to contain this filename) without OpPath
    // ever actually having the file. See the matching fix (and its full
    // explanation) in TResourceExtractor.ExtractEmbeddedZip
    // (uResourceExtractor.pas), which this duplicates.
    if not FileExists(CombinePath(OpPath, SourceZipFileName)) then
    begin
      // The embedded RT_RCDATA resource is registered under
      // UpperCase(filename) - that's what filey.lpi's <Resources> block
      // ("FILEY-SRC.ZIP") compiles into filey.res, which {$R *.res} in
      // filey.lpr links in - not the lowercase on-disk filename. See the
      // matching fix (and its full explanation) in
      // TResourceExtractor.ExtractEmbeddedZip (uResourceExtractor.pas),
      // which this duplicates.
      ResStream.Setup(HInstance, UpperCase(SourceZipFileName),
        Windows.RT_RCDATA);
      FileStream.Setup(CombinePath(OpPath, SourceZipFileName), fmCreate);
      FileStream.Value.CopyFrom(ResStream.Value, ResStream.Value.Size);
    end;
    // This CPU's pair: a win32 build must never be handed the x86-64 DLLs.
    if not FileExists(DiskCrypto) then
      ExtractFromZipIfNotFound(CombinePath(OpPath, SourceZipFileName),
        CRYPTO_DLL_NAME, DiskCrypto);
    if not FileExists(DiskSSL) then
      ExtractFromZipIfNotFound(CombinePath(OpPath, SourceZipFileName),
        SSL_DLL_NAME, DiskSSL);
  except
    on E: Exception do LogError(
        'EnsureOpenSSLDllsPresent: extraction attempt failed', E);
  end;
  // Re-check regardless of whether the try block above raised - a partial
  // extraction (e.g. the crypto DLL succeeded, the SSL one didn't) should
  // still be reflected accurately.
  Result := FileExists(DiskCrypto) and FileExists(DiskSSL);
  if not Result then LogError(
      'EnsureOpenSSLDllsPresent: still missing after extraction ' +
      'attempt - ' + CRYPTO_DLL_NAME + ' exists=' +
      IfThen(FileExists(DiskCrypto)) + ', ' + SSL_DLL_NAME + ' exists=' +
      IfThen(FileExists(DiskSSL)));
  {$ENDIF}
end;

initialization
  InitCriticalSection(ManifestLock);
  // TSmartHTTP.Heal (uManagedUtils) reaches EnsureOpenSSLDllsPresent through
  // this hook: uManagedUtils can't use this unit, which uses it.
  uBaseUtils.EnsureOpenSSLDllsHook := @EnsureOpenSSLDllsPresent;

finalization
  DoneCriticalSection(ManifestLock);

end.
