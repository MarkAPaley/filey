{ Filey - uMP4Reader.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uMP4Reader

   What filey needs to know about an MP4 file (.mp4, .m4v, .mov and their
   like), read from the file itself, without ffprobe: what uMKVReader does
   for Matroska, with the same records and the same output. The file is
   only ever opened for reading.

   It says so when it can't be sure - not an MP4, cut short, encrypted, a
   codec it doesn't know - and the caller then asks ffprobe.

   An MP4 is boxes: each a size, a four-letter type and its data, nested
   (ISO/IEC 14496-12; Apple's QuickTime format is its ancestor, and close
   enough). Everything here is in the moov box, a trak box for each track.
   It is as often after the video as before it.

   The sound's channel count is the catch. The obvious field says 2 for
   nearly everything, 5.1 included, so it is taken from the codec's own
   settings instead.
   Tested in tests/tcMP4Reader.pas.
============================================================================== }

unit uMP4Reader;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uMKVReader;

// The video, audio and subtitle tracks, in file order, without chapter
// titles and thumbnails. False if AStream isn't an MP4, or they can't be
// found or read. A track's Codec is '', or its Channels 0, if not known.
function ReadMP4Tracks(AStream: TStream; out ATracks: TMKVTracks): Boolean;
// They in the form of ffprobe's output (MKVTracksToProbe), for a file.
// Never raises; False means: ask ffprobe. Uses nothing shared, so it can
// run on any thread.
function ProbeMP4(const AFileName: String; out AProbe: String): Boolean;

implementation

const
  // More boxes than any real file has side by side, before its moov ends.
  MAX_BOXES = 10000;
  // More than any codec's settings; those are all that is read whole.
  MAX_SETTINGS_BYTES = 65536;

type
  TBoxType = String[4];

  TBox = record
    Kind: TBoxType;
    Start, Stop: Int64; // its data, in the file
  end;
  TBoxes = array of TBox;
  TTrackIDs = array of Int64;

  // Bits out of a codec's settings, the highest first. Past the end it
  // gives zeros and says so.
  TBitReader = record
    Data: TBytes;
    Pos: Integer; // in bits
    Overrun: Boolean;
  end;

  // One trak, before it is known what it is for.
  TTrak = record
    ID: Int64;
    Handler: TBoxType;
    Track: TMKVTrack;
  end;

{ Reading }

function ReadData(AStream: TStream; APos: Int64; ACount: Integer): TBytes;
begin
  Result := nil;
  if (APos < 0) or (ACount <= 0) or (ACount > AStream.Size - APos) then Exit;
  SetLength(Result, ACount);
  AStream.Position := APos;
  AStream.ReadBuffer(Result[0], ACount);
end;

// ACount bytes at APos inside ABox as a number, high byte first. False if
// they aren't all in it.
function ReadUInt(AStream: TStream; const ABox: TBox; APos, ACount: Integer;
  out AValue: Int64): Boolean;
var
  b: Byte;
  Data: TBytes;
begin
  AValue := 0;
  Result := ABox.Start + APos + ACount <= ABox.Stop;
  if not Result then Exit;
  Data := ReadData(AStream, ABox.Start + APos, ACount);
  Result := Length(Data) = ACount;
  for b in Data do AValue := (AValue shl 8) or b;
end;

function ReadType(AStream: TStream; const ABox: TBox; APos: Integer): TBoxType;
var
  Data: TBytes;
begin
  Result := '';
  if ABox.Start + APos + 4 > ABox.Stop then Exit;
  Data := ReadData(AStream, ABox.Start + APos, 4);
  if Length(Data) = 4 then
    Result := Chr(Data[0]) + Chr(Data[1]) + Chr(Data[2]) + Chr(Data[3]);
end;

// The box at APos, which must end by AStop.
function ReadBoxAt(AStream: TStream; APos, AStop: Int64;
  out ABox: TBox): Boolean;
var
  Data: TBytes;
  i: Integer;
  iHeader: Integer;
  iSize: Int64;
begin
  Result := False;
  ABox := Default(TBox);
  if APos + 8 > AStop then Exit;
  Data := ReadData(AStream, APos, 8);
  if Length(Data) < 8 then Exit;
  iSize := 0;
  for i := 0 to 3 do iSize := (iSize shl 8) or Data[i];
  ABox.Kind := Chr(Data[4]) + Chr(Data[5]) + Chr(Data[6]) + Chr(Data[7]);
  iHeader := 8;
  if iSize = 1 then
  begin
    // Too long for four bytes: the size follows, in eight.
    if APos + 16 > AStop then Exit;
    Data := ReadData(AStream, APos + 8, 8);
    if (Length(Data) < 8) or (Data[0] > $7F) then Exit;
    iSize := 0;
    for i := 0 to 7 do iSize := (iSize shl 8) or Data[i];
    iHeader := 16;
  end
  else if iSize = 0 then iSize := AStop - APos; // to the end
  if (iSize < iHeader) or (iSize > AStop - APos) then Exit;
  ABox.Start := APos + iHeader;
  ABox.Stop := APos + iSize;
  Result := True;
end;

// The boxes in AParent, the first ASkip bytes of whose data are something
// else. Any after a damaged one are left out.
function BoxesIn(AStream: TStream; const AParent: TBox;
  ASkip: Integer = 0): TBoxes;
var
  Box: TBox;
  iPos: Int64;
begin
  Result := nil;
  iPos := AParent.Start + ASkip;
  while (Length(Result) < MAX_BOXES) and
    ReadBoxAt(AStream, iPos, AParent.Stop, Box) do
  begin
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Box;
    iPos := Box.Stop;
  end;
end;

// The first AKind in AParent.
function FindBox(AStream: TStream; const AParent: TBox;
  const AKind: TBoxType; out ABox: TBox; ASkip: Integer = 0): Boolean;
begin
  for ABox in BoxesIn(AStream, AParent, ASkip) do
    if ABox.Kind = AKind then Exit(True);
  ABox := Default(TBox);
  Result := False;
end;

function FindMoov(AStream: TStream; out ABox: TBox): Boolean;
var
  i: Integer;
  iPos: Int64;
begin
  Result := False;
  iPos := 0;
  for i := 1 to MAX_BOXES do
  begin
    if not ReadBoxAt(AStream, iPos, AStream.Size, ABox) then Exit;
    if i = 1 then
      case ABox.Kind of
        // What these files start with; old QuickTime ones have no ftyp.
        'ftyp', 'moov', 'mdat', 'wide', 'free', 'skip', 'pnot': ;
      else
        Exit;
      end;
    if ABox.Kind = 'moov' then Exit(True);
    iPos := ABox.Stop;
  end;
end;

{ Codec settings }

function BitsOf(AStream: TStream; const ABox: TBox;
  ASkip: Integer = 0): TBitReader;
begin
  Result.Data := nil;
  if ABox.Stop - ABox.Start - ASkip <= MAX_SETTINGS_BYTES then
    Result.Data := ReadData(AStream, ABox.Start + ASkip,
      ABox.Stop - ABox.Start - ASkip);
  Result.Pos := 0;
  Result.Overrun := False;
end;

function TakeBits(var ABits: TBitReader; ACount: Integer): Cardinal;
var
  i: Integer;
begin
  Result := 0;
  for i := 1 to ACount do
  begin
    Result := Result shl 1;
    if ABits.Pos >= 8 * Length(ABits.Data) then ABits.Overrun := True
    else
    begin
      Result := Result or
        ((ABits.Data[ABits.Pos div 8] shr (7 - ABits.Pos mod 8)) and 1);
      Inc(ABits.Pos);
    end;
  end;
end;

// The start of an MPEG-4 descriptor in an esds box: its tag, then its
// length, seven bits to a byte.
function TakeDescriptor(var ABits: TBitReader; ATag: Cardinal): Boolean;
var
  i: Integer;
begin
  Result := (TakeBits(ABits, 8) = ATag);
  for i := 1 to 4 do
    if (TakeBits(ABits, 8) and $80) = 0 then Break;
  Result := Result and not ABits.Overrun;
end;

// What an esds box describes (its MPEG-4 object type), with ABits left at
// the codec's own settings, if it has any. 0 if it can't be read.
function ReadEsds(AStream: TStream; const ABox: TBox;
  out ABits: TBitReader; out AHasSettings: Boolean): Integer;
var
  iFlags: Cardinal;
begin
  Result := 0;
  AHasSettings := False;
  ABits := BitsOf(AStream, ABox, 4); // version and flags
  if not TakeDescriptor(ABits, 3) then Exit;
  TakeBits(ABits, 16); // its ID
  iFlags := TakeBits(ABits, 8);
  if (iFlags and $80) <> 0 then TakeBits(ABits, 16);
  if (iFlags and $40) <> 0 then TakeBits(ABits, 8 * TakeBits(ABits, 8));
  if (iFlags and $20) <> 0 then TakeBits(ABits, 16);
  if not TakeDescriptor(ABits, 4) then Exit;
  Result := TakeBits(ABits, 8);
  TakeBits(ABits, 8 + 24 + 32 + 32); // stream type, buffer, bit rates
  if ABits.Overrun then Exit(0);
  AHasSettings := TakeDescriptor(ABits, 5);
end;

// The channels of an AAC track, from its AudioSpecificConfig (ISO/IEC
// 14496-3). 0 if that doesn't say.
function AACChannels(ABits: TBitReader): Integer;
const
  PARAMETRIC_STEREO = 29;
var
  iConfig, iRate, iType: Cardinal;
begin
  iType := TakeBits(ABits, 5);
  if iType = 31 then iType := 32 + TakeBits(ABits, 6);
  iRate := TakeBits(ABits, 4);
  if iRate = 15 then TakeBits(ABits, 24);
  iConfig := TakeBits(ABits, 4);
  if ABits.Overrun then Exit(0);
  case iConfig of
    1:
      // One channel that decodes to two. At 24 kHz and below, that can be
      // so without its being said here.
      if iType = PARAMETRIC_STEREO then Result := 2
      else if iRate >= 6 then Result := 0
      else Result := 1;
    2..6: Result := iConfig;
    7, 12, 14: Result := 8;
    11: Result := 7;
  else
    Result := 0; // 0: described in the sound itself
  end;
end;

// AC-3's and E-AC-3's channels, from their channel mode and whether there
// is a low-frequency one.
function DolbyChannels(AMode, ALFE: Cardinal): Integer;
const
  CHANNELS: array[0..7] of Integer = (2, 1, 2, 3, 3, 4, 4, 5);
begin
  Result := CHANNELS[AMode and 7] + Integer(ALFE);
end;

{ Tracks }

procedure ReadVideoFormat(AStream: TStream; const AFormat: TBox;
  var ATrack: TMKVTrack);
const
  FIELDS_BYTES = 78; // before the boxes in it
var
  bSettings: Boolean;
  Bits: TBitReader;
  Box: TBox;
begin
  if not (ReadUInt(AStream, AFormat, 24, 2, ATrack.Width) and
    ReadUInt(AStream, AFormat, 26, 2, ATrack.Height)) then Exit;
  case AFormat.Kind of
    'avc1', 'avc2', 'avc3', 'avc4', 'dva1', 'dvav': ATrack.Codec := 'h264';
    'hvc1', 'hev1', 'dvh1', 'dvhe': ATrack.Codec := 'hevc';
    'vvc1', 'vvi1': ATrack.Codec := 'vvc';
    'av01': ATrack.Codec := 'av1';
    'vp08': ATrack.Codec := 'vp8';
    'vp09': ATrack.Codec := 'vp9';
    'apch', 'apcn', 'apcs', 'apco', 'ap4h', 'ap4x': ATrack.Codec := 'prores';
    'mp4v':
      if FindBox(AStream, AFormat, 'esds', Box, FIELDS_BYTES) and
        (ReadEsds(AStream, Box, Bits, bSettings) = $20) then
        ATrack.Codec := 'mpeg4';
  end;
end;

procedure ReadAudioFormat(AStream: TStream; const AFormat: TBox;
  var ATrack: TMKVTrack);
var
  bSettings: Boolean;
  Bits: TBitReader;
  Box, Wave: TBox;
  iFields: Integer; // bytes before the boxes in it
  iMode, iMore: Cardinal;
  iVersion: Int64;
begin
  // QuickTime has longer versions of this.
  if not ReadUInt(AStream, AFormat, 8, 2, iVersion) then Exit;
  case iVersion of
    0: iFields := 28;
    1: iFields := 28 + 16;
  else
    Exit;
  end;
  case AFormat.Kind of
    'mp4a':
      begin
        // QuickTime puts it one box further in.
        if not FindBox(AStream, AFormat, 'esds', Box, iFields) and
          not (FindBox(AStream, AFormat, 'wave', Wave, iFields) and
            FindBox(AStream, Wave, 'esds', Box)) then Exit;
        case ReadEsds(AStream, Box, Bits, bSettings) of
          $40, $66, $67, $68:
            if bSettings then
            begin
              ATrack.Codec := 'aac';
              ATrack.Channels := AACChannels(Bits);
            end;
        end;
      end;
    'ac-3':
      if FindBox(AStream, AFormat, 'dac3', Box, iFields) then
      begin
        Bits := BitsOf(AStream, Box);
        TakeBits(Bits, 2 + 5 + 3); // rate, version, kind of service
        iMode := TakeBits(Bits, 3);
        ATrack.Channels := DolbyChannels(iMode, TakeBits(Bits, 1));
        if not Bits.Overrun then ATrack.Codec := 'ac3';
      end;
    'ec-3':
      if FindBox(AStream, AFormat, 'dec3', Box, iFields) then
      begin
        Bits := BitsOf(AStream, Box);
        TakeBits(Bits, 13); // bit rate
        iMore := TakeBits(Bits, 3);
        TakeBits(Bits, 2 + 5 + 1 + 1 + 3);
        iMode := TakeBits(Bits, 3);
        ATrack.Channels := DolbyChannels(iMode, TakeBits(Bits, 1));
        TakeBits(Bits, 3);
        // More channels in further streams (7.1): ffprobe can add them up.
        iMore := iMore + TakeBits(Bits, 4);
        if (iMore = 0) and not Bits.Overrun then ATrack.Codec := 'eac3';
      end;
    'Opus':
      if FindBox(AStream, AFormat, 'dOps', Box, iFields) and
        ReadUInt(AStream, Box, 1, 1, ATrack.Channels) then
        ATrack.Codec := 'opus';
  end;
end;

function SubtitleCodec(const AKind: TBoxType): String;
begin
  case AKind of
    'tx3g', 'text': Result := 'mov_text';
    'c608': Result := 'eia_608';
    'wvtt': Result := 'webvtt';
    'stpp': Result := 'ttml';
  else
    Result := '';
  end;
end;

// The language in an mdhd box: three letters of five bits each, or an old
// Macintosh code, of which only English's matters here.
function ReadLanguage(AStream: TStream; const AMdhd: TBox): String;
var
  iCode, iVersion: Int64;
  iPos: Integer;
begin
  Result := '';
  if not ReadUInt(AStream, AMdhd, 0, 1, iVersion) then Exit;
  if iVersion = 1 then iPos := 32 else iPos := 20;
  if not ReadUInt(AStream, AMdhd, iPos, 2, iCode) then Exit;
  if iCode = 0 then Result := 'eng'
  else if (iCode >= $400) and (iCode < $7FFF) then
    Result := Chr($60 + ((iCode shr 10) and 31)) +
      Chr($60 + ((iCode shr 5) and 31)) + Chr($60 + (iCode and 31));
end;

// One trak. The tracks its chapters are in are added to AChapters.
function ReadTrak(AStream: TStream; const ABox: TBox; out ATrak: TTrak;
  var AChapters: TTrackIDs): Boolean;
var
  Box, Format, Mdia, Stbl: TBox;
  Formats: TBoxes;
  i: Integer;
  iID, iVersion: Int64;
begin
  Result := False;
  ATrak := Default(TTrak);
  if not FindBox(AStream, ABox, 'tkhd', Box) or
    not ReadUInt(AStream, Box, 0, 1, iVersion) then Exit;
  if iVersion = 1 then i := 20 else i := 12;
  if not ReadUInt(AStream, Box, i, 4, ATrak.ID) then Exit;
  if FindBox(AStream, ABox, 'tref', Box) and
    FindBox(AStream, Box, 'chap', Box) then
    for i := 0 to (Box.Stop - Box.Start) div 4 - 1 do
      if (i < MAX_BOXES) and ReadUInt(AStream, Box, 4 * i, 4, iID) then
      begin
        SetLength(AChapters, Length(AChapters) + 1);
        AChapters[High(AChapters)] := iID;
      end;
  if not FindBox(AStream, ABox, 'mdia', Mdia) or
    not FindBox(AStream, Mdia, 'hdlr', Box) then Exit;
  ATrak.Handler := ReadType(AStream, Box, 8);
  if FindBox(AStream, Mdia, 'mdhd', Box) then
    ATrak.Track.Language := ReadLanguage(AStream, Box);
  if not FindBox(AStream, Mdia, 'minf', Box) or
    not FindBox(AStream, Box, 'stbl', Stbl) or
    not FindBox(AStream, Stbl, 'stsd', Box) then Exit;
  // After its version and their number.
  Formats := BoxesIn(AStream, Box, 8);
  if Formats = nil then Exit;
  Format := Formats[0];
  case ATrak.Handler of
    'vide':
      begin
        ATrak.Track.Kind := tkVideo;
        ReadVideoFormat(AStream, Format, ATrak.Track);
      end;
    'soun':
      begin
        ATrak.Track.Kind := tkAudio;
        ReadAudioFormat(AStream, Format, ATrak.Track);
      end;
  else
    ATrak.Track.Kind := tkSubtitle;
    ATrak.Track.Codec := SubtitleCodec(Format.Kind);
  end;
  Result := True;
end;

function ReadMP4Tracks(AStream: TStream; out ATracks: TMKVTracks): Boolean;
var
  Box, Moov: TBox;
  Chapters: TTrackIDs;
  Traks: array of TTrak;
  Trak: TTrak;

  function IsChapters(AID: Int64): Boolean;
  var
    iID: Int64;
  begin
    for iID in Chapters do
      if iID = AID then Exit(True);
    Result := False;
  end;

begin
  ATracks := nil;
  Result := False;
  if not FindMoov(AStream, Moov) then Exit;
  Chapters := nil;
  Traks := nil;
  for Box in BoxesIn(AStream, Moov) do
  begin
    if Box.Kind <> 'trak' then Continue;
    if not ReadTrak(AStream, Box, Trak, Chapters) then Exit;
    SetLength(Traks, Length(Traks) + 1);
    Traks[High(Traks)] := Trak;
  end;
  for Trak in Traks do
  begin
    case Trak.Handler of
      'vide', 'soun', 'sbtl', 'subt', 'subp', 'text', 'clcp': ;
    else
      Continue; // time codes and other data
    end;
    // Chapter titles look like subtitles, and their pictures like video.
    if IsChapters(Trak.ID) then Continue;
    SetLength(ATracks, Length(ATracks) + 1);
    ATracks[High(ATracks)] := Trak.Track;
  end;
  Result := True;
end;

function ProbeMP4(const AFileName: String; out AProbe: String): Boolean;
var
  Stream: TFileStream;
  Tracks: TMKVTracks;
begin
  AProbe := '';
  Result := False;
  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      Result := ReadMP4Tracks(Stream, Tracks) and
        MKVTracksToProbe(Tracks, AProbe);
    finally
      Stream.Free;
    end;
  except
    // Can't be opened or read: ffprobe gets its chance.
    on E: Exception do
    begin
      AProbe := '';
      Result := False;
    end;
  end;
end;

end.
