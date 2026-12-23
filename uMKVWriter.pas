{ Filey - uMKVWriter.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uMKVWriter

   What filey gives a renamed MKV, written into the file without
   mkvpropedit: its title, its subtitle flags (the first English subtitle
   track made the default, forced one, both cleared on every other) and
   its release group.

   The video is never moved, and hardly ever is anything else. The parts
   that change - Info, Tracks and Tags - are nearly always in one block at
   the front, with the SeekHead (the list of where things are) and some
   unused space. That block is made again with the changes in it, exactly
   as long as before. What it has no room for - the tags first, then Info -
   goes to the end of the file, and the SeekHead says so. A part that was
   elsewhere is changed where it is if it fits there.

   PlanMKVEdit works it all out, in memory, as a list of patches; EditMKV
   writes them, reads them back, and checks the file over again. If
   anything is wrong, it puts back every byte it changed.

   A file whose layout isn't fully understood is left alone, and the
   caller told why: incomplete downloads, recordings of unknown length,
   anything the SeekHead has wrong.

   Unlike mkvpropedit's --tags global:, which deletes every tag about the
   file as a whole, this replaces only the release group.
   Tested in tests/tcMKVWriter.pas.
============================================================================== }

unit uMKVWriter;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  // New bytes for one place in a file. Those at its end make it longer.
  TMKVPatch = record
    Pos: Int64;
    Data: TBytes;
  end;
  TMKVPatches = array of TMKVPatch;

// The patches that give the MKV in AStream its title (ATitle; '' leaves it
// alone), subtitle flags and release group (AGroup; '' leaves the tags
// alone), in the order to write them. None if it has all that already.
// Only reads AStream. False if the file can't be changed safely: AWhy says
// why, for the log.
function PlanMKVEdit(AStream: TStream; const ATitle, AGroup: String;
  out APatches: TMKVPatches; out AWhy: String): Boolean;
// Plans it and does it. False, with AStream as it was, if that isn't
// possible.
function EditMKVStream(AStream: TStream; const ATitle, AGroup: String;
  out AWhy: String): Boolean;
// The same for a file. Never raises. Uses nothing shared, so different
// files can be done on different threads.
function EditMKV(const AFileName, ATitle, AGroup: String;
  out AWhy: String): Boolean;

implementation

uses
  uMKVEdit, uMKVReader, uMatroska, uReleaseGroup;

const
  // Unused space left after a part put at the end of the file, so that the
  // next rename finds room there.
  SPARE_BYTES = 256;

type
  // Why a file is left alone. Only used inside this unit.
  EMKVLeaveAlone = class(Exception);

  TPart = record
    Element: TEBMLElement;
    Data: TBytes;    // as it is
    NewData: TBytes; // as it is to be
  end;
  TParts = array of TPart;

  TSeekEntry = record
    ID: Cardinal;
    Pos: Int64; // from the start of the Segment's data
  end;
  TSeekEntries = array of TSeekEntry;

procedure LeaveAlone(const AWhy: String);
begin
  raise EMKVLeaveAlone.Create(AWhy);
end;

{ The new contents }

// AData's elements without those in ADrop, and then AAdd. Unused space
// inside goes too, and a checksum is worked out again.
function Remake(const AData: TBytes; const ADrop: array of Cardinal;
  const AAdd: TBytes): TBytes;
var
  bCRC, bKeep: Boolean;
  Cursor: TEBMLCursor;
  Element: TEBMLElement;
  iID: Cardinal;
begin
  Result := nil;
  bCRC := False;
  Cursor := CursorOver(AData);
  while NextElement(Cursor, Element) do
  begin
    if Element.ID = ID_CRC32 then bCRC := True;
    bKeep := (Element.ID <> ID_CRC32) and (Element.ID <> ID_VOID);
    for iID in ADrop do
      if Element.ID = iID then bKeep := False;
    if bKeep then Append(Result, ElementBytes(Cursor, Element, True));
  end;
  if not AtEnd(Cursor) then LeaveAlone('a damaged element');
  Append(Result, AAdd);
  if bCRC then Result := WithCRC32(Result);
end;

function NewInfo(const AData: TBytes; const ATitle: String): TBytes;
var
  Cursor: TEBMLCursor;
  Element: TEBMLElement;
  iTitles: Integer;
  sTitle: String;
begin
  iTitles := 0;
  sTitle := '';
  Cursor := CursorOver(AData);
  while NextElement(Cursor, Element) do
    if Element.ID = ID_TITLE then
    begin
      Inc(iTitles);
      sTitle := ElementText(Cursor, Element);
    end;
  if not AtEnd(Cursor) then LeaveAlone('damaged Info');
  if (ATitle = '') or ((iTitles = 1) and (sTitle = ATitle)) then
    Result := AData
  else
    Result := Remake(AData, [ID_TITLE], MakeText(ID_TITLE, ATitle));
end;

// One TrackEntry with its flags as they should be. ATurnOn is still True
// until the first English subtitle track has been met.
function NewTrackEntry(const AData: TBytes; var ATurnOn: Boolean): TBytes;
var
  bWanted: Boolean;
  Cursor: TEBMLCursor;
  Element: TEBMLElement;
  Flags: TBytes;
  iDefault, iForced, iType: Int64;
  sBCP47, sLanguage: String;
begin
  // What the format says a track without them has.
  iDefault := 1;
  iForced := 0;
  sLanguage := 'eng';
  sBCP47 := '';
  iType := 0;
  Cursor := CursorOver(AData);
  while NextElement(Cursor, Element) do
    case Element.ID of
      ID_TRACKTYPE: iType := ElementUInt(Cursor, Element);
      ID_FLAGDEFAULT: iDefault := ElementUInt(Cursor, Element);
      ID_FLAGFORCED: iForced := ElementUInt(Cursor, Element);
      ID_LANGUAGE: sLanguage := Trim(ElementText(Cursor, Element));
      ID_LANGUAGEBCP47: sBCP47 := Trim(ElementText(Cursor, Element));
    end;
  if not AtEnd(Cursor) then LeaveAlone('a damaged track');
  if iType <> TRACKTYPE_SUBTITLE then Exit(AData);
  if sBCP47 <> '' then sLanguage := sBCP47;
  bWanted := ATurnOn and IsEnglishLanguageTag(sLanguage);
  if bWanted then ATurnOn := False;
  if (iDefault = Ord(bWanted)) and (iForced = Ord(bWanted)) then
    Exit(AData);
  // Only what differs from the format's own defaults needs writing.
  if bWanted then Flags := MakeUInt(ID_FLAGFORCED, 1)
  else Flags := MakeUInt(ID_FLAGDEFAULT, 0);
  Result := Remake(AData, [ID_FLAGDEFAULT, ID_FLAGFORCED], Flags);
end;

function NewTracks(const AData: TBytes): TBytes;
var
  bChanged, bTurnOn: Boolean;
  Cursor: TEBMLCursor;
  Element: TEBMLElement;
  Entries, Entry, NewEntry: TBytes;
begin
  bChanged := False;
  bTurnOn := True;
  Entries := nil;
  Cursor := CursorOver(AData);
  while NextElement(Cursor, Element) do
  begin
    if Element.ID <> ID_TRACKENTRY then Continue;
    Entry := ElementBytes(Cursor, Element);
    NewEntry := NewTrackEntry(Entry, bTurnOn);
    if SameBytes(Entry, NewEntry) then
      Append(Entries, ElementBytes(Cursor, Element, True))
    else
    begin
      bChanged := True;
      Append(Entries, MakeElement(ID_TRACKENTRY, NewEntry));
    end;
  end;
  if not AtEnd(Cursor) then LeaveAlone('damaged Tracks');
  if bChanged then Result := Remake(AData, [ID_TRACKENTRY], Entries)
  else Result := AData;
end;

// Whether a Tag's Targets say it is about the file as a whole, not one
// track, chapter, edition or attachment. (An UID of 0 means all of them.)
function IsGlobalTag(const ATag: TEBMLCursor): Boolean;
var
  Cursor, Inner: TEBMLCursor;
  Element, Field: TEBMLElement;
begin
  Result := True;
  Cursor := ATag;
  while NextElement(Cursor, Element) do
  begin
    if Element.ID <> ID_TARGETS then Continue;
    Inner := CursorIn(Cursor, Element);
    while NextElement(Inner, Field) do
      case Field.ID of
        ID_TAGTRACKUID, ID_TAGEDITIONUID, ID_TAGCHAPTERUID,
        ID_TAGATTACHMENTUID:
          if ElementUInt(Inner, Field) <> 0 then Exit(False);
      end;
  end;
end;

// The name and value of a SimpleTag.
procedure ReadSimpleTag(ATag: TEBMLCursor; out AName, AValue: String);
var
  Field: TEBMLElement;
begin
  AName := '';
  AValue := '';
  while NextElement(ATag, Field) do
    case Field.ID of
      ID_TAGNAME: AName := ElementText(ATag, Field);
      ID_TAGSTRING: AValue := ElementText(ATag, Field);
    end;
end;

// The Tags with AGroup as the file's release group, and no other.
function NewTags(const AData: TBytes; const AGroup: String): TBytes;
var
  Cursor, Inner: TEBMLCursor;
  Element, Field: TEBMLElement;
  iFound, iSimple: Integer;
  Kept, Tag, Tags: TBytes;
  sName, sValue, sWas: String;
begin
  if AGroup = '' then Exit(AData);
  iFound := 0;
  sWas := '';
  Tags := nil;
  Cursor := CursorOver(AData);
  while NextElement(Cursor, Element) do
  begin
    if Element.ID <> ID_TAG then Continue;
    Tag := ElementBytes(Cursor, Element, True);
    Inner := CursorIn(Cursor, Element);
    if IsGlobalTag(Inner) then
    begin
      Kept := nil;
      iSimple := 0;
      sName := '';
      while NextElement(Inner, Field) do
      begin
        if Field.ID <> ID_SIMPLETAG then Continue;
        ReadSimpleTag(CursorIn(Inner, Field), sName, sValue);
        if SameText(sName, RELEASE_GROUP_DEFAULT_TAG) then
        begin
          Inc(iFound);
          sWas := sValue;
        end
        else
        begin
          Inc(iSimple);
          Append(Kept, ElementBytes(Inner, Field, True));
        end;
      end;
      if not AtEnd(Inner) then LeaveAlone('a damaged tag');
      // Nothing else in it: it goes. A Tag must hold something.
      if iSimple = 0 then Tag := nil
      else
        Tag := MakeElement(ID_TAG,
          Remake(ElementBytes(Cursor, Element), [ID_SIMPLETAG], Kept));
    end;
    Append(Tags, Tag);
  end;
  if not AtEnd(Cursor) then LeaveAlone('damaged Tags');
  if (iFound = 1) and (sWas = AGroup) then Exit(AData);
  // As uReleaseGroup.BuildReleaseGroupTagsXml has it: 50 is the film, or
  // the episode.
  Tag := MakeText(ID_TAGNAME, RELEASE_GROUP_DEFAULT_TAG);
  Append(Tag, MakeText(ID_TAGSTRING, AGroup));
  Tag := MakeElement(ID_SIMPLETAG, Tag);
  Kept := MakeElement(ID_TARGETS, MakeUInt(ID_TARGETTYPEVALUE, 50));
  Append(Kept, Tag);
  Append(Tags, MakeElement(ID_TAG, Kept));
  Result := Remake(AData, [ID_TAG], Tags);
end;

{ The layout }

function ReadSeekHead(const AData: TBytes): TSeekEntries;
var
  Entry, Field: TEBMLElement;
  Inner, Outer: TEBMLCursor;
  Seek: TSeekEntry;
begin
  Result := nil;
  Outer := CursorOver(AData);
  while NextElement(Outer, Entry) do
  begin
    if Entry.ID <> ID_SEEK then Continue;
    Seek.ID := 0;
    Seek.Pos := -1;
    Inner := CursorIn(Outer, Entry);
    while NextElement(Inner, Field) do
      case Field.ID of
        ID_SEEKID: Seek.ID := Cardinal(ElementUInt(Inner, Field));
        ID_SEEKPOSITION: Seek.Pos := ElementUInt(Inner, Field);
      end;
    if (Seek.ID = 0) or (Seek.Pos < 0) or not AtEnd(Inner) then
      LeaveAlone('a damaged SeekHead');
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Seek;
  end;
  if not AtEnd(Outer) then LeaveAlone('a damaged SeekHead');
end;

// Every position takes APosBytes, so the length doesn't depend on them.
function MakeSeekHead(const AOld: TBytes; const AEntries: TSeekEntries;
  APosBytes: Integer): TBytes;
var
  Entries, Entry: TBytes;
  Seek: TSeekEntry;
begin
  Entries := nil;
  for Seek in AEntries do
  begin
    // All the IDs a SeekHead lists are four bytes long.
    if Seek.ID <= $FFFFFF then LeaveAlone('an unusual SeekHead');
    Entry := MakeUInt(ID_SEEKID, Seek.ID, 4);
    Append(Entry, MakeUInt(ID_SEEKPOSITION, Seek.Pos, APosBytes));
    Append(Entries, MakeElement(ID_SEEK, Entry));
  end;
  Result := Remake(AOld, [ID_SEEK], Entries);
end;

type
  // One file being planned.
  TPlanner = class
  private
    FAppended: TBytes;       // for the end of the file
    FBlock: TParts;          // the parts of the front block, Voids and all
    FBlockEnd: Int64;
    FFirstCluster: Int64;
    FOutside: TParts;        // Info or Tags found elsewhere
    FPatches: TMKVPatches;
    FSeek: TSeekEntries;
    FSegment: TEBMLElement;
    FSize: Int64;
    FStream: TStream;
    procedure AddPatch(APos: Int64; const AData: TBytes);
    procedure AddOutside(APos: Int64);
    // Puts a part at the end of the file, and says so in the SeekHead.
    procedure AppendPart(AID: Cardinal; const AData: TBytes);
    procedure CheckSeekEntries;
    procedure CheckTail;
    function IndexIn(const AParts: TParts; AID: Cardinal): Integer;
    function LoadPart(const AElement: TEBMLElement): TPart;
    function MakeBlock(out ABlock: TBytes): Boolean;
    // Moves a part of the front block to the end. False if it isn't there.
    function MoveOut(AID: Cardinal): Boolean;
    procedure PlanOutside;
    procedure ReadFront;
    // The bytes from the start of AElement to the end of the unused space
    // that follows it.
    function RoomFor(const AElement: TEBMLElement): Int64;
    procedure SetSeek(AID: Cardinal; APos: Int64);

  public
    constructor Create(AStream: TStream);
    procedure Plan(const ATitle, AGroup: String);
    property Patches: TMKVPatches read FPatches;
  end;

constructor TPlanner.Create(AStream: TStream);
begin
  inherited Create;
  FStream := AStream;
  FSize := AStream.Size;
end;

procedure TPlanner.AddPatch(APos: Int64; const AData: TBytes);
begin
  if Length(AData) = 0 then Exit;
  SetLength(FPatches, Length(FPatches) + 1);
  FPatches[High(FPatches)].Pos := APos;
  FPatches[High(FPatches)].Data := AData;
end;

procedure TPlanner.AddOutside(APos: Int64);
var
  Element: TEBMLElement;
begin
  if not ReadElementAt(FStream, APos, Element) then
    LeaveAlone('a part the SeekHead has wrong');
  if IndexIn(FOutside, Element.ID) >= 0 then
  begin
    // Listed twice, or found by the walk and then listed: once is enough.
    if FOutside[IndexIn(FOutside, Element.ID)].Element.First = APos then Exit;
    LeaveAlone('two of a part there should be one of');
  end;
  if IndexIn(FBlock, Element.ID) >= 0 then
    LeaveAlone('two of a part there should be one of');
  SetLength(FOutside, Length(FOutside) + 1);
  FOutside[High(FOutside)] := LoadPart(Element);
end;

procedure TPlanner.AppendPart(AID: Cardinal; const AData: TBytes);
begin
  SetSeek(AID, FSize + Length(FAppended));
  Append(FAppended, MakeElement(AID, AData));
  Append(FAppended, MakeVoid(SPARE_BYTES));
end;

// Everything the SeekHead lists must be where it says: its positions are
// about to be written again.
procedure TPlanner.CheckSeekEntries;
var
  bFound: Boolean;
  Element: TEBMLElement;
  iPos: Int64;
  Listed: TSeekEntries;
  Part: TPart;
  Seek, Seek2: TSeekEntry;
begin
  for Seek in FSeek do
  begin
    iPos := FSegment.Start + Seek.Pos;
    if iPos < FBlockEnd then
    begin
      bFound := False;
      for Part in FBlock do
        if (Part.Element.First = iPos) and (Part.Element.ID = Seek.ID) then
          bFound := True;
      if not bFound then LeaveAlone('a part the SeekHead has wrong');
      Continue;
    end;
    if not ReadElementAt(FStream, iPos, Element) or
      (Element.ID <> Seek.ID) then
      LeaveAlone('a part the SeekHead has wrong');
    case Seek.ID of
      ID_INFO, ID_TAGS: AddOutside(iPos);
      ID_TRACKS: LeaveAlone('Tracks isn''t at the front');
      ID_SEEKHEAD:
        begin
          // Old mkvmerges list the Clusters in a second one. It mustn't
          // list anything that may move.
          Listed := ReadSeekHead(LoadPart(Element).Data);
          for Seek2 in Listed do
            if (Seek2.ID = ID_TAGS) or (Seek2.ID = ID_INFO) or
              (FSegment.Start + Seek2.Pos < FBlockEnd) then
              LeaveAlone('a second SeekHead');
        end;
    end;
  end;
end;

// The parts after the video, from the last one listed: they must run to
// the end of the file, with no Info or Tags the SeekHead left out.
procedure TPlanner.CheckTail;
var
  Element: TEBMLElement;
  i: Integer;
  iPos: Int64;
  Seek: TSeekEntry;
begin
  iPos := -1;
  for Seek in FSeek do
    if (FSegment.Start + Seek.Pos > FFirstCluster) and
      (Seek.ID <> ID_CLUSTER) and (FSegment.Start + Seek.Pos > iPos) then
      iPos := FSegment.Start + Seek.Pos;
  if iPos < 0 then Exit;
  for i := 1 to MAX_TOP_ELEMENTS do
  begin
    if iPos = FSize then Exit;
    if not ReadElementAt(FStream, iPos, Element) or (Element.Size < 0) or
      (Element.Size > FSize - Element.Start) then
      LeaveAlone('something odd at its end');
    case Element.ID of
      ID_CLUSTER: Exit; // the video goes on; not worth walking through
      ID_INFO, ID_TAGS: AddOutside(iPos);
      ID_TRACKS: LeaveAlone('a second Tracks');
    end;
    iPos := Element.Start + Element.Size;
  end;
end;

function TPlanner.IndexIn(const AParts: TParts; AID: Cardinal): Integer;
begin
  Result := High(AParts);
  while (Result >= 0) and (AParts[Result].Element.ID <> AID) do Dec(Result);
end;

function TPlanner.LoadPart(const AElement: TEBMLElement): TPart;
begin
  Result.Element := AElement;
  if not LoadElement(FStream, AElement, Result.Data) then
    LeaveAlone('a part cut short, or far too big');
  Result.NewData := Result.Data;
end;

// The front block again, with every part's NewData, and what is left over
// as one Void at its end. False if it doesn't fit where it was.
function TPlanner.MakeBlock(out ABlock: TBytes): Boolean;
var
  i, iLast, iPosBytes, iSeekHead, j: Integer;
  iPos, iRoom: Int64;
  Seek: TSeekEntries;
  Sizes: array of Integer; // of each part, header and all; 0 for a Void
begin
  Result := False;
  ABlock := nil;
  // Enough for any position in the file, with what may be added to it.
  iPosBytes := 1;
  while (iPosBytes < 7) and
    (((FSize + 2 * MAX_ELEMENT_BYTES) shr (8 * iPosBytes)) > 0) do
    Inc(iPosBytes);
  iSeekHead := IndexIn(FBlock, ID_SEEKHEAD);
  if iSeekHead >= 0 then
    FBlock[iSeekHead].NewData :=
      MakeSeekHead(FBlock[iSeekHead].Data, FSeek, iPosBytes);
  iRoom := FBlockEnd - FSegment.Start;
  iLast := -1;
  Sizes := nil;
  SetLength(Sizes, Length(FBlock));
  for i := 0 to High(FBlock) do
  begin
    if FBlock[i].Element.ID = ID_VOID then Continue;
    Sizes[i] := Length(MakeElement(FBlock[i].Element.ID, FBlock[i].NewData));
    Dec(iRoom, Sizes[i]);
    iLast := i;
  end;
  if (iRoom < 0) or (iLast < 0) then Exit;
  // Where everything in it will be.
  Seek := Copy(FSeek);
  for j := 0 to High(Seek) do
  begin
    iPos := 0;
    for i := 0 to High(FBlock) do
    begin
      if (Sizes[i] > 0) and
        (FSegment.Start + FSeek[j].Pos = FBlock[i].Element.First) then
        Seek[j].Pos := iPos;
      Inc(iPos, Sizes[i]);
    end;
  end;
  if iSeekHead >= 0 then
    FBlock[iSeekHead].NewData :=
      MakeSeekHead(FBlock[iSeekHead].Data, Seek, iPosBytes);
  for i := 0 to High(FBlock) do
    if Sizes[i] > 0 then
      // One byte left over is too small for a Void, so the last part's
      // size is written a byte longer. (Its ID is 4 bytes, like all here.)
      if (i = iLast) and (iRoom = 1) then
        Append(ABlock, MakeElement(FBlock[i].Element.ID, FBlock[i].NewData,
          Sizes[i] - Length(FBlock[i].NewData) - 4 + 1))
      else
        Append(ABlock, MakeElement(FBlock[i].Element.ID, FBlock[i].NewData));
  if iRoom >= 2 then Append(ABlock, MakeVoid(iRoom));
  if Length(ABlock) <> FBlockEnd - FSegment.Start then
    LeaveAlone('a block that came out the wrong length');
  Result := True;
end;

function TPlanner.MoveOut(AID: Cardinal): Boolean;
var
  i: Integer;
begin
  i := IndexIn(FBlock, AID);
  Result := i >= 0;
  if not Result then Exit;
  AppendPart(AID, FBlock[i].NewData);
  Delete(FBlock, i, 1);
end;

// The changed parts outside the block: each where it is, if it fits there
// with its unused space; otherwise at the end, its old place made unused.
procedure TPlanner.PlanOutside;
var
  Bytes: TBytes;
  iLeft: Int64;
  Part: TPart;
begin
  for Part in FOutside do
  begin
    if SameBytes(Part.Data, Part.NewData) then Continue;
    Bytes := MakeElement(Part.Element.ID, Part.NewData);
    iLeft := RoomFor(Part.Element) - Length(Bytes);
    if (iLeft < 0) or (iLeft = 1) then
    begin
      AppendPart(Part.Element.ID, Part.NewData);
      Bytes := nil;
      iLeft := RoomFor(Part.Element);
    end;
    if iLeft > MAX_ELEMENT_BYTES then
      LeaveAlone('far too much unused space');
    if iLeft > 0 then Append(Bytes, MakeVoid(iLeft));
    AddPatch(Part.Element.First, Bytes);
  end;
end;

procedure TPlanner.ReadFront;
var
  bInBlock: Boolean;
  Element: TEBMLElement;
  i: Integer;
  iPos: Int64;
begin
  if not FindSegment(FStream, FSegment) then LeaveAlone('not Matroska');
  if FSegment.Size = UNKNOWN_SIZE then
    LeaveAlone('a recording of unknown length');
  if FSegment.Size > FSize - FSegment.Start then
    LeaveAlone('incomplete');
  if FSegment.Size < FSize - FSegment.Start then
    LeaveAlone('something after its end');
  bInBlock := True;
  iPos := FSegment.Start;
  FBlockEnd := iPos;
  for i := 1 to MAX_TOP_ELEMENTS do
  begin
    if not ReadElementAt(FStream, iPos, Element) then
      LeaveAlone('no video');
    if Element.ID = ID_CLUSTER then
    begin
      FFirstCluster := iPos;
      Exit;
    end;
    if (Element.Size < 0) or (Element.Size > FSize - Element.Start) then
      LeaveAlone('a part cut short');
    case Element.ID of
      ID_CRC32: LeaveAlone('a checksum of the whole file');
      ID_SEEKHEAD, ID_INFO, ID_TRACKS, ID_TAGS, ID_CHAPTERS, ID_VOID: ;
    else
      // Attachments, say: big, and in no need of moving.
      bInBlock := False;
    end;
    if bInBlock then
    begin
      if (Element.ID <> ID_VOID) and (IndexIn(FBlock, Element.ID) >= 0) then
        LeaveAlone('two of a part there should be one of');
      SetLength(FBlock, Length(FBlock) + 1);
      if Element.ID = ID_VOID then FBlock[High(FBlock)].Element := Element
      else FBlock[High(FBlock)] := LoadPart(Element);
      FBlockEnd := Element.Start + Element.Size;
      if FBlockEnd - FSegment.Start > MAX_ELEMENT_BYTES then
        LeaveAlone('far too much before the video');
    end
    else
      case Element.ID of
        ID_INFO, ID_TAGS: AddOutside(iPos);
        ID_SEEKHEAD, ID_TRACKS: LeaveAlone('an unusual order');
      end;
    iPos := Element.Start + Element.Size;
  end;
  LeaveAlone('no video');
end;

function TPlanner.RoomFor(const AElement: TEBMLElement): Int64;
var
  Element: TEBMLElement;
  i: Integer;
  iEnd: Int64;
begin
  iEnd := AElement.Start + AElement.Size;
  for i := 1 to MAX_TOP_ELEMENTS do
  begin
    if not ReadElementAt(FStream, iEnd, Element) or
      (Element.ID <> ID_VOID) or (Element.Size < 0) or
      (Element.Size > FSize - Element.Start) then Break;
    iEnd := Element.Start + Element.Size;
  end;
  Result := iEnd - AElement.First;
end;

// The SeekHead's entry for a part that is to be at APos in the file.
procedure TPlanner.SetSeek(AID: Cardinal; APos: Int64);
var
  i: Integer;
begin
  if IndexIn(FBlock, ID_SEEKHEAD) < 0 then
    LeaveAlone('no room, and no SeekHead');
  i := High(FSeek);
  while (i >= 0) and (FSeek[i].ID <> AID) do Dec(i);
  if i < 0 then
  begin
    SetLength(FSeek, Length(FSeek) + 1);
    i := High(FSeek);
    FSeek[i].ID := AID;
  end;
  FSeek[i].Pos := APos - FSegment.Start;
end;

procedure TPlanner.Plan(const ATitle, AGroup: String);
var
  bChanged, bOutsideChanged: Boolean;
  Block, Size: TBytes;
  i, iSizeBytes: Integer;
  Later: TMKVPatches;
  Patch: TMKVPatch;

  procedure Change(var APart: TPart; var AChanged: Boolean);
  begin
    case APart.Element.ID of
      ID_INFO: APart.NewData := NewInfo(APart.Data, ATitle);
      ID_TAGS: APart.NewData := NewTags(APart.Data, AGroup);
      ID_TRACKS: APart.NewData := NewTracks(APart.Data);
    end;
    if not SameBytes(APart.Data, APart.NewData) then AChanged := True;
  end;

begin
  ReadFront;
  i := IndexIn(FBlock, ID_SEEKHEAD);
  if i >= 0 then FSeek := ReadSeekHead(FBlock[i].Data);
  CheckSeekEntries;
  CheckTail;
  if IndexIn(FBlock, ID_TRACKS) < 0 then
    LeaveAlone('Tracks isn''t at the front');
  if (IndexIn(FBlock, ID_INFO) < 0) and (IndexIn(FOutside, ID_INFO) < 0) then
    LeaveAlone('no Info');
  bChanged := False;
  bOutsideChanged := False;
  for i := 0 to High(FBlock) do Change(FBlock[i], bChanged);
  for i := 0 to High(FOutside) do Change(FOutside[i], bOutsideChanged);
  if (AGroup <> '') and (IndexIn(FBlock, ID_TAGS) < 0) and
    (IndexIn(FOutside, ID_TAGS) < 0) then
  begin
    // No Tags at all: at the end of the block, if there is room.
    SetLength(FBlock, Length(FBlock) + 1);
    FBlock[High(FBlock)] := Default(TPart);
    FBlock[High(FBlock)].Element.ID := ID_TAGS;
    FBlock[High(FBlock)].NewData := NewTags(nil, AGroup);
    // It isn't in the file yet. This only has to be no other part's.
    FBlock[High(FBlock)].Element.First := -1;
    if IndexIn(FBlock, ID_SEEKHEAD) >= 0 then SetSeek(ID_TAGS, -1);
    bChanged := True;
  end;
  if not (bChanged or bOutsideChanged) then Exit;
  PlanOutside;
  if bChanged or (FAppended <> nil) then
  begin
    // The tags are the first to go: players need Info sooner.
    if not MakeBlock(Block) then
      if not (MoveOut(ID_TAGS) and MakeBlock(Block)) then
        if not (MoveOut(ID_INFO) and MakeBlock(Block)) then
          LeaveAlone('no room at the front');
    AddPatch(FSegment.Start, Block);
  end;
  if FAppended = nil then Exit;
  // What is new goes in before anything points to it, so a power cut at any
  // point leaves a file that plays.
  Later := FPatches;
  FPatches := nil;
  AddPatch(FSize, FAppended);
  iSizeBytes := FSegment.Start - FSegment.First - 4;
  Size := MakeSize(FSegment.Size + Length(FAppended), iSizeBytes);
  if Size = nil then LeaveAlone('no room for its new length');
  AddPatch(FSegment.Start - iSizeBytes, Size);
  // The front block, planned last, before the old places are cleared.
  for i := High(Later) downto 0 do
  begin
    Patch := Later[i];
    AddPatch(Patch.Pos, Patch.Data);
  end;
end;

function ReadBytes(AStream: TStream; APos: Int64; ACount: Integer): TBytes;
begin
  Result := nil;
  SetLength(Result, ACount);
  AStream.Position := APos;
  if ACount > 0 then AStream.ReadBuffer(Result[0], ACount);
end;

// APatches without the bytes that are already in the file.
procedure TrimPatches(AStream: TStream; var APatches: TMKVPatches);
var
  i, iFirst, iLast, n: Integer;
  Old: TBytes;
begin
  n := 0;
  for i := 0 to High(APatches) do
  begin
    iFirst := 0;
    iLast := High(APatches[i].Data);
    if APatches[i].Pos < AStream.Size then
    begin
      Old := ReadBytes(AStream, APatches[i].Pos, Length(APatches[i].Data));
      while (iFirst <= iLast) and (Old[iFirst] = APatches[i].Data[iFirst]) do
        Inc(iFirst);
      while (iLast >= iFirst) and (Old[iLast] = APatches[i].Data[iLast]) do
        Dec(iLast);
    end;
    if iFirst > iLast then Continue;
    APatches[n].Data := Copy(APatches[i].Data, iFirst, iLast - iFirst + 1);
    APatches[n].Pos := APatches[i].Pos + iFirst;
    Inc(n);
  end;
  SetLength(APatches, n);
end;

function PlanMKVEdit(AStream: TStream; const ATitle, AGroup: String;
  out APatches: TMKVPatches; out AWhy: String): Boolean;
var
  Planner: TPlanner;
begin
  APatches := nil;
  AWhy := '';
  Planner := TPlanner.Create(AStream);
  try
    try
      Planner.Plan(ATitle, Trim(AGroup));
      APatches := Planner.Patches;
      TrimPatches(AStream, APatches);
      Result := True;
    except
      on E: Exception do
      begin
        APatches := nil;
        AWhy := E.Message;
        Result := False;
      end;
    end;
  finally
    Planner.Free;
  end;
end;

procedure Flush(AStream: TStream);
begin
  if AStream is THandleStream then FileFlush(THandleStream(AStream).Handle);
end;

procedure WritePatch(AStream: TStream; const APatch: TMKVPatch);
begin
  AStream.Position := APatch.Pos;
  AStream.WriteBuffer(APatch.Data[0], Length(APatch.Data));
end;

function SameTracks(const A, B: TMKVTracks): Boolean;
var
  i: Integer;
begin
  Result := Length(A) = Length(B);
  if Result then
    for i := 0 to High(A) do
      if (A[i].Kind <> B[i].Kind) or (A[i].Codec <> B[i].Codec) or
        (A[i].Width <> B[i].Width) or (A[i].Height <> B[i].Height) or
        (A[i].Channels <> B[i].Channels) or
        (A[i].Language <> B[i].Language) then Exit(False);
end;

function EditMKVStream(AStream: TStream; const ATitle, AGroup: String;
  out AWhy: String): Boolean;
var
  Again, Old, Patches: TMKVPatches;
  Before, Now: TMKVTracks;
  i: Integer;
  iSize: Int64;

  procedure PutBack;
  var
    k: Integer;
  begin
    try
      // Backwards, so what pointed to the new parts goes first.
      for k := High(Old) downto 0 do WritePatch(AStream, Old[k]);
      if AStream.Size > iSize then AStream.Size := iSize;
      Flush(AStream);
    except
      on E: Exception do
        AWhy := AWhy + '; and it could not be put back: ' + E.Message;
    end;
  end;

begin
  Result := PlanMKVEdit(AStream, ATitle, AGroup, Patches, AWhy);
  if not Result or (Patches = nil) then Exit;
  Result := False;
  iSize := AStream.Size;
  Old := nil;
  try
    if not ReadMKVTracks(AStream, Before) then
      LeaveAlone('unreadable tracks');
    for i := 0 to High(Patches) do
      if Patches[i].Pos < iSize then
      begin
        SetLength(Old, Length(Old) + 1);
        Old[High(Old)].Pos := Patches[i].Pos;
        Old[High(Old)].Data :=
          ReadBytes(AStream, Patches[i].Pos, Length(Patches[i].Data));
      end;
  except
    // Nothing has been written yet.
    on E: Exception do
    begin
      AWhy := E.Message;
      Exit;
    end;
  end;
  try
    for i := 0 to High(Patches) do
    begin
      WritePatch(AStream, Patches[i]);
      // New parts must be on the disk before anything points to them.
      if Patches[i].Pos >= iSize then Flush(AStream);
    end;
    Flush(AStream);
    for i := 0 to High(Patches) do
      if not SameBytes(Patches[i].Data, ReadBytes(AStream, Patches[i].Pos,
        Length(Patches[i].Data))) then
        LeaveAlone('what was written didn''t read back');
    // Read afresh, it must hold together and have nothing left to change.
    if not PlanMKVEdit(AStream, ATitle, AGroup, Again, AWhy) then
      LeaveAlone('came out wrong: ' + AWhy);
    if Again <> nil then LeaveAlone('came out unfinished');
    if not ReadMKVTracks(AStream, Now) or not SameTracks(Before, Now) then
      LeaveAlone('its tracks came out wrong');
    Result := True;
  except
    on E: Exception do
    begin
      AWhy := E.Message;
      PutBack;
    end;
  end;
end;

function EditMKV(const AFileName, ATitle, AGroup: String;
  out AWhy: String): Boolean;
var
  Stream: TFileStream;
begin
  Result := False;
  AWhy := '';
  try
    Stream := TFileStream.Create(AFileName,
      fmOpenReadWrite or fmShareDenyWrite);
    try
      Result := EditMKVStream(Stream, ATitle, AGroup, AWhy);
    finally
      Stream.Free;
    end;
  except
    on E: Exception do
    begin
      Result := False;
      AWhy := E.Message;
    end;
  end;
end;

end.
