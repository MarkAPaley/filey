{ Filey - uMatroska.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uMatroska

   The parts of a Matroska file, for uMKVReader and uMKVWriter: finding one,
   reading its data, and making one.

   The format is EBML: elements, each an ID, a size and its data, nested
   (RFC 8794; the elements themselves are in RFC 9559). An ID and a size
   are variable-length numbers: the leading zero bits of the first byte
   say how many bytes follow it.

   Nothing in a file is trusted: every step is checked against the end of
   what holds it.
============================================================================== }

unit uMatroska;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  ID_EBML = $1A45DFA3;
  ID_DOCTYPE = $4282;
  ID_CRC32 = $BF;
  ID_VOID = $EC;
  ID_SEGMENT = $18538067;
  ID_SEEKHEAD = $114D9B74;
  ID_SEEK = $4DBB;
  ID_SEEKID = $53AB;
  ID_SEEKPOSITION = $53AC;
  ID_CLUSTER = $1F43B675;
  ID_CHAPTERS = $1043A770;
  ID_INFO = $1549A966;
  ID_TITLE = $7BA9;
  ID_TAGS = $1254C367;
  ID_TAG = $7373;
  ID_TARGETS = $63C0;
  ID_TARGETTYPEVALUE = $68CA;
  ID_TAGTRACKUID = $63C5;
  ID_TAGEDITIONUID = $63C9;
  ID_TAGCHAPTERUID = $63C4;
  ID_TAGATTACHMENTUID = $63C6;
  ID_SIMPLETAG = $67C8;
  ID_TAGNAME = $45A3;
  ID_TAGSTRING = $4487;
  ID_TRACKS = $1654AE6B;
  ID_TRACKENTRY = $AE;
  ID_TRACKTYPE = $83;
  ID_FLAGDEFAULT = $88;
  ID_FLAGFORCED = $55AA;
  ID_CODECID = $86;
  ID_CODECPRIVATE = $63A2;
  ID_LANGUAGE = $22B59C;
  ID_LANGUAGEBCP47 = $22B59D;
  ID_VIDEO = $E0;
  ID_PIXELWIDTH = $B0;
  ID_PIXELHEIGHT = $BA;
  ID_AUDIO = $E1;
  ID_CHANNELS = $9F;

  TRACKTYPE_VIDEO = 1;
  TRACKTYPE_AUDIO = 2;
  TRACKTYPE_SUBTITLE = 17;

  // An element that runs until its parent ends (live recordings).
  UNKNOWN_SIZE = -1;
  // Far more than any real file's. A damaged size must not have filey
  // allocate gigabytes, nor wander through a file for ever.
  MAX_ELEMENT_BYTES = 16 * 1024 * 1024;
  MAX_TOP_ELEMENTS = 1000;

type
  // Elements read out of a block of memory. A plain range check on every
  // step: nothing in the file is trusted.
  TEBMLCursor = record
    Data: TBytes;
    Pos, Stop: int64;
  end;

  TEBMLElement = record
    ID: cardinal;
    // Where its header starts, and its data (in the cursor's Data, or the
    // stream), and how many bytes of data there are.
    First, Start, Size: int64;
  end;

// The elements of a block of memory, and those inside one of them.
function CursorOver(const AData: TBytes): TEBMLCursor;
function CursorIn(const ACursor: TEBMLCursor;
  const AElement: TEBMLElement): TEBMLCursor;
function NextElement(var ACursor: TEBMLCursor;
  out AElement: TEBMLElement): Boolean;
function AtEnd(const ACursor: TEBMLCursor): Boolean;
function ElementUInt(const ACursor: TEBMLCursor;
  const AElement: TEBMLElement): int64;
function ElementText(const ACursor: TEBMLCursor;
  const AElement: TEBMLElement): String;
// An element's data; or, with AWithHeader, all of it.
function ElementBytes(const ACursor: TEBMLCursor;
  const AElement: TEBMLElement; AWithHeader: Boolean = False): TBytes;

// The same, from the file.
function ReadElementAt(AStream: TStream; APos: int64;
  out AElement: TEBMLElement): Boolean;
function LoadElement(AStream: TStream; const AElement: TEBMLElement;
  out AData: TBytes): Boolean;
// The Segment, which holds everything but the EBML header. False if
// AStream isn't Matroska or WebM.
function FindSegment(AStream: TStream; out ASegment: TEBMLElement): Boolean;

// An element holding AData. Its size takes ASizeBytes bytes, or as few as
// it can if that is 0 (or too few).
function MakeElement(AID: cardinal; const AData: TBytes;
  ASizeBytes: Integer = 0): TBytes;
// A size on its own, in exactly ASizeBytes bytes. nil if it doesn't fit.
function MakeSize(ASize: int64; ASizeBytes: Integer): TBytes;
// ABytes of unused space: a Void element, header and all. There is no Void
// of one byte.
function MakeVoid(ABytes: Integer): TBytes;
function MakeUInt(AID: cardinal; AValue: int64; ABytes: Integer = 1): TBytes;
function MakeText(AID: cardinal; const AText: String): TBytes;
// AData with a CRC-32 element of it in front.
function WithCRC32(const AData: TBytes): TBytes;
procedure Append(var ATo: TBytes; const AData: TBytes);
function SameBytes(const A, B: TBytes): Boolean;

implementation

// Whether the elements were all read, not cut short by a bad one.
function AtEnd(const ACursor: TEBMLCursor): Boolean;
begin
  Result := ACursor.Pos = ACursor.Stop;
end;

// The elements inside AElement.
function CursorIn(const ACursor: TEBMLCursor;
  const AElement: TEBMLElement): TEBMLCursor;
begin
  Result.Data := ACursor.Data;
  Result.Pos := AElement.Start;
  Result.Stop := AElement.Start + AElement.Size;
end;

{ In memory }

function CursorOver(const AData: TBytes): TEBMLCursor;
begin
  Result.Data := AData;
  Result.Pos := 0;
  Result.Stop := Length(AData);
end;

// A string element's text. It may be padded with zero bytes.
function ElementText(const ACursor: TEBMLCursor;
  const AElement: TEBMLElement): String;
var
  i: Integer;
begin
  Result := '';
  SetLength(Result, AElement.Size);
  if AElement.Size > 0 then
    Move(ACursor.Data[AElement.Start], Result[1], AElement.Size);
  i := Pos(#0, Result);
  if i > 0 then SetLength(Result, i - 1);
end;

function ElementUInt(const ACursor: TEBMLCursor;
  const AElement: TEBMLElement): int64;
var
  i: Integer;
begin
  Result := 0;
  if AElement.Size > 8 then Exit;
  for i := 0 to AElement.Size - 1 do
    Result := (Result shl 8) or ACursor.Data[AElement.Start + i];
end;

// The length of the variable-length number whose first byte is AFirst: 1
// plus its leading zero bits. 9 for a zero byte, which is never valid.
function VIntLength(AFirst: byte): Integer;
begin
  Result := 1;
  while (Result < 9) and ((AFirst and ($100 shr Result)) = 0) do Inc(Result);
end;

// The element header at AData[APos], of which ALimit is the end. ALength
// is the header's own length.
function ParseHeader(const AData: TBytes; APos, ALimit: int64;
  out AID: cardinal; out ASize: int64; out ALength: Integer): Boolean;
var
  bAllOnes: Boolean;
  i, iIDLen, iSizeLen: Integer;
begin
  Result := False;
  AID := 0;
  ASize := 0;
  ALength := 0;
  if (APos < 0) or (APos >= ALimit) then Exit;
  iIDLen := VIntLength(AData[APos]);
  if (iIDLen > 4) or (APos + iIDLen >= ALimit) then Exit;
  // An ID keeps its length marker; a size doesn't.
  for i := 0 to iIDLen - 1 do AID := (AID shl 8) or AData[APos + i];
  Inc(APos, iIDLen);
  iSizeLen := VIntLength(AData[APos]);
  if (iSizeLen > 8) or (APos + iSizeLen > ALimit) then Exit;
  ASize := AData[APos] and (($100 shr iSizeLen) - 1);
  bAllOnes := ASize = ($100 shr iSizeLen) - 1;
  for i := 1 to iSizeLen - 1 do
  begin
    ASize := (ASize shl 8) or AData[APos + i];
    bAllOnes := bAllOnes and (AData[APos + i] = $FF);
  end;
  if bAllOnes then ASize := UNKNOWN_SIZE;
  ALength := iIDLen + iSizeLen;
  Result := True;
end;

// The next element, moving past it. False at the end, and at anything that
// doesn't fit: ACursor.Pos is short of ACursor.Stop then.
function NextElement(var ACursor: TEBMLCursor;
  out AElement: TEBMLElement): Boolean;
var
  iLen: Integer;
begin
  AElement := Default(TEBMLElement);
  Result := ParseHeader(ACursor.Data, ACursor.Pos, ACursor.Stop,
    AElement.ID, AElement.Size, iLen);
  if not Result then Exit;
  AElement.First := ACursor.Pos;
  AElement.Start := ACursor.Pos + iLen;
  Result := (AElement.Size <> UNKNOWN_SIZE) and
    (AElement.Size <= ACursor.Stop - AElement.Start);
  if Result then ACursor.Pos := AElement.Start + AElement.Size;
end;

{ In the file }

{ Making them }

procedure Append(var ATo: TBytes; const AData: TBytes);
var
  i: Integer;
begin
  if Length(AData) = 0 then Exit;
  i := Length(ATo);
  SetLength(ATo, i + Length(AData));
  Move(AData[0], ATo[i], Length(AData));
end;

function ElementBytes(const ACursor: TEBMLCursor;
  const AElement: TEBMLElement; AWithHeader: Boolean): TBytes;
begin
  if AWithHeader then Result :=
      Copy(ACursor.Data, AElement.First, AElement.Start +
      AElement.Size - AElement.First)
  else
    Result := Copy(ACursor.Data, AElement.Start, AElement.Size);
end;

function FindSegment(AStream: TStream; out ASegment: TEBMLElement): Boolean;
var
  Cursor: TEBMLCursor;
  Element: TEBMLElement;
  Head: TBytes;
  i: Integer;
  iPos: int64;
  sDocType: String;
begin
  Result := False;
  ASegment := Default(TEBMLElement);
  if not ReadElementAt(AStream, 0, Element) or (Element.ID <> ID_EBML) or
    not LoadElement(AStream, Element, Head) then Exit;
  iPos := Element.Start + Element.Size;
  sDocType := '';
  Cursor := CursorOver(Head);
  while NextElement(Cursor, Element) do if Element.ID = ID_DOCTYPE then
      sDocType := ElementText(Cursor, Element);
  if (sDocType <> 'matroska') and (sDocType <> 'webm') then Exit;
  // Anything between the two (a Void, say) is stepped over.
  for i := 1 to MAX_TOP_ELEMENTS do
  begin
    if not ReadElementAt(AStream, iPos, Element) then Exit;
    if Element.ID = ID_SEGMENT then
    begin
      ASegment := Element;
      Exit(True);
    end;
    if Element.Size = UNKNOWN_SIZE then Exit;
    iPos := Element.Start + Element.Size;
  end;
end;

function LoadElement(AStream: TStream; const AElement: TEBMLElement;
  out AData: TBytes): Boolean;
begin
  AData := nil;
  Result := (AElement.Size >= 0) and (AElement.Size <= MAX_ELEMENT_BYTES) and
    (AElement.Size <= AStream.Size - AElement.Start);
  if not Result or (AElement.Size = 0) then Exit;
  SetLength(AData, AElement.Size);
  AStream.Position := AElement.Start;
  AStream.ReadBuffer(AData[0], AElement.Size);
end;

function MakeElement(AID: cardinal; const AData: TBytes;
  ASizeBytes: Integer): TBytes;
var
  i: Integer;
  Size: TBytes;
begin
  Result := nil;
  for i := 3 downto 0 do if (AID shr (8 * i)) <> 0 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := (AID shr (8 * i)) and $FF;
    end;
  if ASizeBytes < 1 then ASizeBytes := 1;
  repeat
    Size := MakeSize(Length(AData), ASizeBytes);
    Inc(ASizeBytes);
  until Size <> nil;
  Append(Result, Size);
  Append(Result, AData);
end;

function MakeSize(ASize: int64; ASizeBytes: Integer): TBytes;
var
  i: Integer;
  iMax: int64;
begin
  Result := nil;
  if (ASize < 0) or (ASizeBytes < 1) or (ASizeBytes > 8) then Exit;
  // All ones means "unknown", so the largest size is one less.
  iMax := (int64(1) shl (7 * ASizeBytes)) - 2;
  if ASize > iMax then Exit;
  SetLength(Result, ASizeBytes);
  for i := ASizeBytes - 1 downto 0 do
  begin
    Result[i] := ASize and $FF;
    ASize := ASize shr 8;
  end;
  Result[0] := Result[0] or ($100 shr ASizeBytes);
end;

function MakeText(AID: cardinal; const AText: String): TBytes;
var
  Data: TBytes;
begin
  Data := nil;
  SetLength(Data, Length(AText));
  if AText <> '' then Move(AText[1], Data[0], Length(AText));
  Result := MakeElement(AID, Data);
end;

function MakeUInt(AID: cardinal; AValue: int64; ABytes: Integer): TBytes;
var
  Data: TBytes;
  i: Integer;
begin
  Data := nil;
  SetLength(Data, ABytes);
  for i := ABytes - 1 downto 0 do
  begin
    Data[i] := AValue and $FF;
    AValue := AValue shr 8;
  end;
  Result := MakeElement(AID, Data);
end;

function MakeVoid(ABytes: Integer): TBytes;
var
  Data: TBytes;
begin
  if ABytes < 2 then raise EArgumentException.Create('MakeVoid: too small');
  Data := nil;
  // With a size of one byte, then with one of eight.
  if ABytes - 2 <= 126 then
  begin
    SetLength(Data, ABytes - 2);
    Result := MakeElement(ID_VOID, Data);
  end
  else
  begin
    SetLength(Data, ABytes - 9);
    Result := MakeElement(ID_VOID, Data, 8);
  end;
end;

// The element header at APos in the file.
function ReadElementAt(AStream: TStream; APos: int64;
  out AElement: TEBMLElement): Boolean;
var
  Buf: TBytes;
  iLen, iRead: Integer;
begin
  AElement := Default(TEBMLElement);
  Result := False;
  if (APos < 0) or (APos >= AStream.Size) then Exit;
  Buf := nil;
  SetLength(Buf, 12); // the longest header: an ID of 4, a size of 8
  AStream.Position := APos;
  iRead := AStream.Read(Buf[0], Length(Buf));
  if iRead <= 0 then Exit;
  Result := ParseHeader(Buf, 0, iRead, AElement.ID, AElement.Size, iLen);
  AElement.First := APos;
  AElement.Start := APos + iLen;
end;

function SameBytes(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and ((Length(A) = 0) or
    CompareMem(@A[0], @B[0], Length(A)));
end;

function WithCRC32(const AData: TBytes): TBytes;
var
  B: byte;
  CRC: TBytes;
  i: Integer;
  iCRC: cardinal;
begin
  // The usual CRC-32 (as in ZIP), stored low byte first.
  iCRC := $FFFFFFFF;
  for B in AData do
  begin
    iCRC := iCRC xor B;
    for i := 1 to 8 do if (iCRC and 1) <> 0 then
        iCRC := (iCRC shr 1) xor $EDB88320
      else iCRC := iCRC shr 1;
  end;
  iCRC := not iCRC;
  CRC := nil;
  SetLength(CRC, 4);
  for i := 0 to 3 do CRC[i] := (iCRC shr (8 * i)) and $FF;
  Result := MakeElement(ID_CRC32, CRC);
  Append(Result, AData);
end;

end.
