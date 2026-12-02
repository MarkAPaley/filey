{ Filey - uMKVEdit.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uMKVEdit

   What a renamed MKV file is given - its subtitle flags (the first English
   subtitle track made the default, forced one), its title and its release
   group - worked out apart from the window: reading the subtitle tracks
   from ffprobe's or mkvmerge's output, the queue of renamed files a rename
   run collects (TMKVEditQueue), and each file's mkvpropedit arguments
   (MKVPropEditParams). Moved out of TForm1 (uMain), whose FlushMKVEdits
   still runs the tools, since it needs the tool paths and the status bar.

   No form, no tables, no dialogs: tested on its own in
   tests/tcMKVEdit.pas.
  ============================================================================== }

unit uMKVEdit;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, FGL;

type
  // One renamed MKV waiting for its edits: the folder it is in, its new
  // name there, the release group guessed from its old name ('' if none),
  // and its SubTracksFromProbe value ('' when the parse pass didn't probe
  // it - then mkvmerge is asked).
  TMKVEditJob = record
    Dir, FileName, Group, SubTracks: String;
  end;
  TMKVEditJobs = array of TMKVEditJob;

  // Full path (SubTracksKey) -> SubTracksFromProbe value. Sorted, for Find.
  TSubTracksMap = specialize TFPGMap<String, String>;

  // The MKV files renamed while a rename run is under way, and each probed
  // MKV's subtitle tracks until it is renamed. Batches nest: the edits are
  // made once the outermost one ends - or straight away, outside one.
  TMKVEditQueue = class
  private
    FBatchDepth: Integer;
    FJobs: TMKVEditJobs;
    FProbed: TSubTracksMap;
  public
    constructor Create;
    destructor Destroy; override;
    procedure BeginBatch;
    // True when this ended the outermost batch: time to make the edits.
    function EndBatch: Boolean;
    // True when no batch is open: make the edits now.
    function Add(const AJob: TMKVEditJob): Boolean;
    // Every queued job, in order, leaving the queue empty: anything queued
    // while they are being done belongs to the next lot.
    function TakeAll: TMKVEditJobs;
    function Count: Integer;
    // Keeps AFileName's subtitle tracks, from ffprobe's output AProbe, for
    // when it is renamed: that spares an mkvmerge run per file.
    procedure RememberProbe(const AFileName, AProbe: String);
    // AFileName's kept subtitle tracks, forgotten once taken; '' if none.
    function TakeProbedSubTracks(const AFileName: String): String;
  end;

// True for an ffprobe language tag that means English.
function IsEnglishLanguageTag(const ATag: String): Boolean;
// An MKV's subtitle tracks from ffprobe's -show_streams output, as
// '<subtitle tracks>:<first English one>'. '' when there is no listing.
function SubTracksFromProbe(const AProbe: String): String;
// The mkvpropedit arguments for a SubTracksFromProbe value.
function TrySubtitleFlagArgsFromSubTracks(const ASubTracks: String;
  out AArgs: String): Boolean;
// The mkvpropedit arguments from mkvmerge's JSON track listing.
function SubtitleFlagArgsFromJSON(const AJSON: String): String;
// The key a path's probed tracks are kept under.
function SubTracksKey(const AFileName: String): String;
// AJob's mkvpropedit arguments: its subtitle flags (ASubArgs, from either
// function above), its title (its file name) and, given ATagFile, its
// release-group tags.
function MKVPropEditParams(const AJob: TMKVEditJob;
  const ASubArgs, ATagFile: String): TStringArray;

implementation

uses
  fpjson, jsonparser, LazUTF8, uBaseUtils, uManagedUtils, uUtils;

{ TMKVEditQueue }

constructor TMKVEditQueue.Create;
begin
  inherited Create;
  FProbed := TSubTracksMap.Create;
  FProbed.Sorted := True;
end;

destructor TMKVEditQueue.Destroy;
begin
  FProbed.Free;
  inherited Destroy;
end;

procedure TMKVEditQueue.BeginBatch;
begin
  Inc(FBatchDepth);
end;

function TMKVEditQueue.EndBatch: Boolean;
begin
  if FBatchDepth > 0 then Dec(FBatchDepth);
  Result := FBatchDepth = 0;
end;

function TMKVEditQueue.Add(const AJob: TMKVEditJob): Boolean;
begin
  SetLength(FJobs, Length(FJobs) + 1);
  FJobs[High(FJobs)] := AJob;
  Result := FBatchDepth = 0;
end;

function TMKVEditQueue.TakeAll: TMKVEditJobs;
begin
  Result := FJobs;
  FJobs := nil;
end;

function TMKVEditQueue.Count: Integer;
begin
  Result := Length(FJobs);
end;

procedure TMKVEditQueue.RememberProbe(const AFileName, AProbe: String);
begin
  FProbed.KeyData[SubTracksKey(AFileName)] := SubTracksFromProbe(AProbe);
end;

function TMKVEditQueue.TakeProbedSubTracks(const AFileName: String): String;
var
  i: Integer;
begin
  Result := '';
  if FProbed.Find(SubTracksKey(AFileName), i) then
  begin
    Result := FProbed.Data[i];
    FProbed.Delete(i);
  end;
end;

// True for an ffprobe language tag that means English: the ISO 639-2 code
// mkvmerge writes ('eng'), or a BCP 47 one ('en', 'en-US', ...) - the same
// rule SubtitleFlagArgsFromJSON applies to mkvmerge's listing.
function IsEnglishLanguageTag(const ATag: String): Boolean;
var
  s: String;
begin
  s := UTF8LowerCase(Trim(ATag));
  Result := (s = 'eng') or (s = 'en') or s.StartsWith('en-');
end;

// An MKV's subtitle tracks, from ffprobe's -show_streams output, as
// '<subtitle tracks>:<first English one>': '3:2' is three subtitle tracks,
// the second of them English; '2:0' two, none English; '0:0' none at all.
// '' when AProbe holds no stream listing (ffprobe missing or failed).
// ffprobe lists a Matroska file's streams in the file's track order -
// attachments come after, as streams of their own type - so the n-th
// subtitle stream here is the track mkvpropedit calls track:s<n>.
function SubTracksFromProbe(const AProbe: String): String;
var
  Lines: TSmartStrings;
  bInStream, bIsSubtitle, bSawStream: Boolean;
  i, iCount, iEnglish: Integer;
  sLine, sLang: String;
begin
  Result := '';
  if AProbe = '' then Exit;
  bInStream := False;
  bIsSubtitle := False;
  bSawStream := False;
  iCount := 0;
  iEnglish := 0;
  sLang := '';
  Lines.Value.Text := AProbe;
  for i := 0 to Lines.Value.Count - 1 do
  begin
    // Trim also drops the CR of a Windows ffprobe's CRLF line ends.
    sLine := Trim(Lines.Value[i]);
    if sLine = '[STREAM]' then
    begin
      bInStream := True;
      bSawStream := True;
      bIsSubtitle := False;
      sLang := '';
    end
    else if sLine = '[/STREAM]' then
    begin
      if bInStream and bIsSubtitle then
      begin
        Inc(iCount);
        if (iEnglish = 0) and IsEnglishLanguageTag(sLang) then
          iEnglish := iCount;
      end;
      bInStream := False;
    end
    else if bInStream then
    begin
      if sLine = 'codec_type=subtitle' then bIsSubtitle := True
      // Tag names keep the container's spelling; Matroska's is lower case,
      // but nothing is lost by not relying on it.
      else if UTF8LowerCase(sLine).StartsWith('tag:language=') then
        sLang := Copy(sLine, Length('tag:language=') + 1, MaxInt);
    end;
  end;
  if bSawStream then Result := sb([iCount, ':', iEnglish]);
end;

// The mkvpropedit arguments for a SubTracksFromProbe value: the same edits
// SubtitleFlagArgsFromJSON makes from mkvmerge's listing (the first
// English subtitle track made the default, forced one; both flags cleared
// on every other subtitle track), but picking each track by type and
// position (track:s1 is the first subtitle track) rather than by track
// number. False, with AArgs '', if ASubTracks isn't such a value.
function TrySubtitleFlagArgsFromSubTracks(const ASubTracks: String;
  out AArgs: String): Boolean;
var
  i, iCount, iEnglish, k: Integer;
  SB: TStringBuilder;
begin
  AArgs := '';
  k := Pos(':', ASubTracks);
  Result := (k > 1) and TryStrToInt(Copy(ASubTracks, 1, k - 1), iCount) and
    TryStrToInt(Copy(ASubTracks, k + 1, MaxInt), iEnglish) and
    (iCount >= 0) and (iEnglish >= 0) and (iEnglish <= iCount);
  if not Result then Exit;
  SB := TStringBuilder.Create;
  try
    for i := 1 to iCount do
    begin
      SB.Append(' --edit track:s').Append(i);
      if i = iEnglish then
        SB.Append(' --set flag-default=1 --set flag-forced=1')
      else
        SB.Append(' --set flag-default=0 --set flag-forced=0');
    end;
    AArgs := SB.ToString;
  finally
    SB.Free;
  end;
end;

// The key TMKVEditQueue's probed tracks file a path under: expanded, then rejoined
// with CombinePath, so the parse pass (curFile) and RenameListItem
// (FROMPATH and FROM, rejoined) arrive at the same string for one file.
// Windows file names ignore case, so there the key does too.
function SubTracksKey(const AFileName: String): String;
var
  sFull: String;
begin
  sFull := ExpandFileName(AFileName);
  Result := CombinePath(ExtractFilePath(sFull), ExtractFileName(sFull));
  {$IFDEF WINDOWS}
  Result := UTF8LowerCase(Result);
  {$ENDIF}
end;

// The mkvpropedit arguments, from mkvmerge's JSON track listing, that make
// the file's first English subtitle track the default, forced one and
// clear both flags on every other subtitle track - e.g. ' --edit track:@3
// --set flag-default=1 --set flag-forced=1 --edit track:@4 --set
// flag-default=0 --set flag-forced=0', with the leading space. '' when
// there are no subtitle tracks, or AJSON isn't a listing (mkvmerge
// missing, or it failed).
function SubtitleFlagArgsFromJSON(const AJSON: String): String;
var
  i, iEnglishID, iID: Integer;
  IDs: array of Integer;
  oJSON: TJSONData;
  oProps, oRoot, oTrack: TJSONObject;
  oTracks: TJSONArray;
  sLang, sLangIETF: String;
begin
  Result := '';
  // Don't go by mkvmerge's exit code: it can exit non-zero on warnings
  // while still writing valid JSON, so the output itself is checked.
  if Trim(AJSON) = '' then Exit;
  iEnglishID := -1;
  IDs := nil;
  oJSON := nil;
  try
    try
      oJSON := GetJSON(AJSON);
      if not (oJSON is TJSONObject) then Exit;
      oRoot := TJSONObject(oJSON);
      oTracks := oRoot.Get('tracks', TJSONArray(nil));
      if not Assigned(oTracks) then Exit;
      for i := 0 to oTracks.Count - 1 do
      begin
        oTrack := oTracks.Objects[i];
        if oTrack.Get('type', '') <> 'subtitles' then Continue;
        iID := oTrack.Get('id', -1);
        // A track listed without an id would come out as track:@0, which
        // mkvpropedit rejects - and, sharing one command with the title
        // and tags, that would cost the title and tags too.
        if iID < 0 then Continue;
        SetLength(IDs, Length(IDs) + 1);
        IDs[High(IDs)] := iID;
        // Only the first English track is kept.
        if iEnglishID = -1 then
        begin
          oProps := oTrack.Get('properties', TJSONObject(nil));
          if Assigned(oProps) then
          begin
            sLang := oProps.Get('language', '');
            sLangIETF := oProps.Get('language_ietf', '');
            if (sLang = 'eng') or sLangIETF.StartsWith('en') then
              iEnglishID := iID;
          end;
        end;
      end;
    except
      // Not JSON (an error message, say): leave the subtitle flags alone.
      on E: Exception do
      begin
        DebugLog('SubtitleFlagArgsFromJSON: not a track listing - ' +
          E.Message);
        Exit('');
      end;
    end;
  finally
    FreeAndNil(oJSON);
  end;
  for iID in IDs do
  begin
    // mkvmerge's track IDs are 0-based, mkvpropedit's track numbers 1-based.
    Result := sb([Result, ' --edit track:@', iID + 1]);
    // The English track is turned on; every other subtitle track, off.
    if (iEnglishID <> -1) and (iID = iEnglishID) then
      Result := Result + ' --set flag-default=1 --set flag-forced=1'
    else
      Result := Result + ' --set flag-default=0 --set flag-forced=0';
  end;
end;

function MKVPropEditParams(const AJob: TMKVEditJob;
  const ASubArgs, ATagFile: String): TStringArray;

  procedure AddParams(const AParams: array of String);
  var
    k, m: Integer;
  begin
    k := Length(Result);
    SetLength(Result, k + Length(AParams));
    for m := 0 to High(AParams) do Result[k + m] := AParams[m];
  end;

begin
  // Kept as separate arguments: as one command line, a file name with a
  // quote in it reached mkvpropedit with that quote doubled - another file,
  // or a title that wasn't the file's name. ASubArgs is made only of fixed
  // words and numbers (--edit track:s1 --set flag-default=1 ...), so
  // splitting it at spaces is safe.
  Result := nil;
  AddParams([AJob.FileName]);
  AddParams(ASubArgs.Split([' '], TStringSplitOptions.ExcludeEmpty));
  AddParams(['-e', 'info', '-s', 'title=' + AJob.FileName]);
  if ATagFile <> '' then AddParams(['--tags', 'global:' + ATagFile]);
end;

end.
