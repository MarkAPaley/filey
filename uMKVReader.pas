{ Filey - uMKVReader.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uMKVReader

   What filey needs to know about a Matroska file (.mkv, .webm), read from
   the file itself, without ffprobe: each video, audio and subtitle track's
   codec, size, channels and language.

   ProbeMKV gives the answer as ffprobe's -show_streams output would, cut
   down to the lines filey uses, so ProbeLabels (uVideoProbe) and
   SubTracksFromProbe (uMKVEdit) read either one. The file is only ever
   opened for reading.

   It says so when it can't be sure - not Matroska, damaged, a codec it
   doesn't know, no picture size - and the caller then asks ffprobe.

   The Tracks element (see uMatroska) is nearly always near the front; if
   the first Cluster (the video itself) comes before it, the SeekHead says
   where it is.
   Tested in tests/tcMKVReader.pas.
============================================================================== }

unit uMKVReader;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TMKVTrackKind = (tkVideo, tkAudio, tkSubtitle);

  TMKVTrack = record
    Kind: TMKVTrackKind;
    Codec: String;         // ffprobe's name for it: 'h264'; '' if unknown
    Width, Height: Int64;  // video only
    Channels: Int64;       // audio only
    Language: String;      // 'eng', or a BCP 47 tag ('en-US')
  end;
  TMKVTracks = array of TMKVTrack;

// The video, audio and subtitle tracks, in file order. False if AStream
// isn't Matroska, or its track list can't be found or read.
function ReadMKVTracks(AStream: TStream; out ATracks: TMKVTracks): Boolean;
// ATracks in the form of ffprobe's -show_streams output, but video first,
// then audio, then subtitles, each in file order: ProbeLabels takes the
// first codec it sees, and some files list their subtitles first. (That
// gave them the codec 'SUBRIP' and the height 'N/A'.) False, with
// AProbe '', if something ffprobe could say is missing from them.
function MKVTracksToProbe(const ATracks: TMKVTracks;
  out AProbe: String): Boolean;
// Both, for a file. Never raises; False means: ask ffprobe. Uses nothing
// shared, so it can run on any thread.
function ProbeMKV(const AFileName: String; out AProbe: String): Boolean;

implementation

uses
  uMatroska;

// Where a SeekHead says Tracks is, counted from the start of the Segment's
// data; -1 if it doesn't.
function TracksPosition(const ASeekHead: TBytes): Int64;
var
  Entry, Field: TEBMLElement;
  iID, iPos: Int64;
  Inner, Outer: TEBMLCursor;
begin
  Result := -1;
  Outer := CursorOver(ASeekHead);
  while NextElement(Outer, Entry) do
  begin
    if Entry.ID <> ID_SEEK then Continue;
    iID := 0;
    iPos := -1;
    Inner := CursorIn(Outer, Entry);
    while NextElement(Inner, Field) do
      case Field.ID of
        ID_SEEKID: iID := ElementUInt(Inner, Field);
        ID_SEEKPOSITION: iPos := ElementUInt(Inner, Field);
      end;
    if (iID = ID_TRACKS) and (iPos >= 0) then Exit(iPos);
  end;
end;

// The Tracks element's data.
function FindTracks(AStream: TStream; out AData: TBytes): Boolean;
var
  Element, Segment: TEBMLElement;
  Head: TBytes;
  i: Integer;
  iPos, iTracks: Int64;
begin
  Result := False;
  AData := nil;
  if not FindSegment(AStream, Segment) then Exit;
  iPos := Segment.Start;
  iTracks := -1;
  for i := 1 to MAX_TOP_ELEMENTS do
  begin
    if not ReadElementAt(AStream, iPos, Element) then Exit;
    case Element.ID of
      ID_TRACKS: Exit(LoadElement(AStream, Element, AData));
      ID_SEEKHEAD:
        if (iTracks < 0) and LoadElement(AStream, Element, Head) then
          iTracks := TracksPosition(Head);
      ID_CLUSTER:
        begin
          // No Tracks before the video: only the SeekHead can say where.
          Result := (iTracks >= 0) and
            ReadElementAt(AStream, Segment.Start + iTracks, Element) and
            (Element.ID = ID_TRACKS) and LoadElement(AStream, Element, AData);
          Exit;
        end;
    end;
    if Element.Size = UNKNOWN_SIZE then Exit;
    iPos := Element.Start + Element.Size;
  end;
end;

{ Codecs }

// The codec of a V_MS/VFW/FOURCC track, from the BITMAPINFOHEADER in its
// CodecPrivate: the four letters at offset 16.
function CodecFromFourCC(const APrivate: String): String;
begin
  case UpperCase(Copy(APrivate, 17, 4)) of
    'H264', 'X264', 'AVC1', 'DAVC': Result := 'h264';
    'HEVC', 'H265', 'X265', 'HEV1', 'HVC1': Result := 'hevc';
    'XVID', 'DIVX', 'DX50', 'FMP4', 'MP4V', '3IV2': Result := 'mpeg4';
    'DIV3', 'DIV4', 'MP43': Result := 'msmpeg4v3';
    'WMV3': Result := 'wmv3';
    'WVC1': Result := 'vc1';
    'MJPG': Result := 'mjpeg';
  else
    Result := '';
  end;
end;

// The codec of an A_MS/ACM track, from the WAVEFORMATEX in its
// CodecPrivate: the two-byte tag it starts with, low byte first.
function CodecFromWaveTag(const APrivate: String): String;
begin
  Result := '';
  if Length(APrivate) < 2 then Exit;
  case Ord(APrivate[1]) or (Ord(APrivate[2]) shl 8) of
    $0050: Result := 'mp2';
    $0055: Result := 'mp3';
    $00FF: Result := 'aac';
    $0161: Result := 'wmav2';
    $0162: Result := 'wmapro';
    $2000: Result := 'ac3';
    $2001: Result := 'dts';
  end;
end;

// ffprobe's codec_name for a Matroska CodecID; '' for one not known here.
function CodecName(const ACodecID, APrivate: String): String;
begin
  case ACodecID of
    'V_MPEG4/ISO/AVC': Result := 'h264';
    'V_MPEGH/ISO/HEVC': Result := 'hevc';
    'V_MPEGI/ISO/VVC': Result := 'vvc';
    'V_AV1': Result := 'av1';
    'V_VP8': Result := 'vp8';
    'V_VP9': Result := 'vp9';
    'V_MPEG4/ISO/SP', 'V_MPEG4/ISO/ASP', 'V_MPEG4/ISO/AP': Result := 'mpeg4';
    'V_MPEG4/MS/V3': Result := 'msmpeg4v3';
    'V_MPEG1': Result := 'mpeg1video';
    'V_MPEG2': Result := 'mpeg2video';
    'V_THEORA': Result := 'theora';
    'V_PRORES': Result := 'prores';
    'V_MJPEG': Result := 'mjpeg';
    'V_MS/VFW/FOURCC': Result := CodecFromFourCC(APrivate);
    'A_AC3', 'A_AC3/BSID9', 'A_AC3/BSID10': Result := 'ac3';
    'A_EAC3': Result := 'eac3';
    'A_DTS', 'A_DTS/EXPRESS', 'A_DTS/LOSSLESS': Result := 'dts';
    'A_TRUEHD': Result := 'truehd';
    'A_MLP': Result := 'mlp';
    'A_MPEG/L1': Result := 'mp1';
    'A_MPEG/L2': Result := 'mp2';
    'A_MPEG/L3': Result := 'mp3';
    'A_OPUS': Result := 'opus';
    'A_VORBIS': Result := 'vorbis';
    'A_FLAC': Result := 'flac';
    'A_ALAC': Result := 'alac';
    'A_MS/ACM': Result := CodecFromWaveTag(APrivate);
    'S_TEXT/UTF8', 'S_TEXT/ASCII': Result := 'subrip';
    'S_TEXT/ASS', 'S_TEXT/SSA', 'S_ASS', 'S_SSA': Result := 'ass';
    'S_TEXT/WEBVTT': Result := 'webvtt';
    'S_HDMV/PGS': Result := 'hdmv_pgs_subtitle';
    'S_HDMV/TEXTST': Result := 'hdmv_text_subtitle';
    'S_VOBSUB': Result := 'dvd_subtitle';
    'S_DVBSUB': Result := 'dvb_subtitle';
  else
    // 'A_AAC', and the older 'A_AAC/MPEG4/LC/SBR' and its like.
    if (ACodecID = 'A_AAC') or (Copy(ACodecID, 1, 6) = 'A_AAC/') then
      Result := 'aac'
    else
      Result := '';
  end;
end;

{ Tracks }

// One TrackEntry. AWanted is False for a track that isn't video, audio or
// subtitles (a menu's buttons, say).
function ReadTrack(ACursor: TEBMLCursor; out ATrack: TMKVTrack;
  out AWanted: Boolean): Boolean;
var
  Element, Field: TEBMLElement;
  iType: Int64;
  Inner: TEBMLCursor;
  sBCP47, sCodecID, sPrivate: String;
begin
  ATrack := Default(TMKVTrack);
  // What the format says a track without one is in.
  ATrack.Language := 'eng';
  iType := 0;
  sBCP47 := '';
  sCodecID := '';
  sPrivate := '';
  while NextElement(ACursor, Element) do
    case Element.ID of
      ID_TRACKTYPE: iType := ElementUInt(ACursor, Element);
      ID_CODECID: sCodecID := Trim(ElementText(ACursor, Element));
      ID_CODECPRIVATE:
        begin
          // Not ElementText: this is binary, zero bytes and all.
          SetLength(sPrivate, Element.Size);
          if Element.Size > 0 then
            Move(ACursor.Data[Element.Start], sPrivate[1], Element.Size);
        end;
      ID_LANGUAGE: ATrack.Language := Trim(ElementText(ACursor, Element));
      ID_LANGUAGEBCP47: sBCP47 := Trim(ElementText(ACursor, Element));
      ID_VIDEO:
        begin
          Inner := CursorIn(ACursor, Element);
          while NextElement(Inner, Field) do
            case Field.ID of
              ID_PIXELWIDTH: ATrack.Width := ElementUInt(Inner, Field);
              ID_PIXELHEIGHT: ATrack.Height := ElementUInt(Inner, Field);
            end;
          if not AtEnd(Inner) then Exit(False);
        end;
      ID_AUDIO:
        begin
          // The format's default: mkvmerge leaves out a count of 1.
          ATrack.Channels := 1;
          Inner := CursorIn(ACursor, Element);
          while NextElement(Inner, Field) do
            if Field.ID = ID_CHANNELS then
              ATrack.Channels := ElementUInt(Inner, Field);
          if not AtEnd(Inner) then Exit(False);
        end;
    end;
  Result := AtEnd(ACursor);
  // The newer element wins where a file has both.
  if sBCP47 <> '' then ATrack.Language := sBCP47;
  AWanted := True;
  case iType of
    TRACKTYPE_VIDEO: ATrack.Kind := tkVideo;
    TRACKTYPE_AUDIO: ATrack.Kind := tkAudio;
    TRACKTYPE_SUBTITLE: ATrack.Kind := tkSubtitle;
  else
    AWanted := False;
  end;
  ATrack.Codec := CodecName(sCodecID, sPrivate);
end;

function ReadMKVTracks(AStream: TStream; out ATracks: TMKVTracks): Boolean;
var
  bWanted: Boolean;
  Cursor: TEBMLCursor;
  Data: TBytes;
  Element: TEBMLElement;
  Track: TMKVTrack;
begin
  ATracks := nil;
  Result := FindTracks(AStream, Data);
  if not Result then Exit;
  Cursor := CursorOver(Data);
  while NextElement(Cursor, Element) do
  begin
    if Element.ID <> ID_TRACKENTRY then Continue;
    if not ReadTrack(CursorIn(Cursor, Element), Track, bWanted) then
    begin
      ATracks := nil;
      Exit(False);
    end;
    if not bWanted then Continue;
    SetLength(ATracks, Length(ATracks) + 1);
    ATracks[High(ATracks)] := Track;
  end;
  Result := AtEnd(Cursor);
  if not Result then ATracks := nil;
end;

function MKVTracksToProbe(const ATracks: TMKVTracks;
  out AProbe: String): Boolean;
const
  KINDS: array[TMKVTrackKind] of String = ('video', 'audio', 'subtitle');
var
  Kind: TMKVTrackKind;
  sProbe: String;
  Track: TMKVTrack;

  procedure Line(const AText: String);
  begin
    sProbe := sProbe + AText + LineEnding;
  end;

begin
  AProbe := '';
  Result := False;
  if Length(ATracks) = 0 then Exit;
  sProbe := '';
  for Kind in TMKVTrackKind do
  for Track in ATracks do
  begin
    if Track.Kind <> Kind then Continue;
    // An unknown subtitle format still counts as subtitles.
    if (Track.Codec = '') and (Track.Kind <> tkSubtitle) then Exit;
    if (Track.Kind = tkVideo) and
      ((Track.Width <= 0) or (Track.Height <= 0)) then Exit;
    if (Track.Kind = tkAudio) and (Track.Channels <= 0) then Exit;
    Line('[STREAM]');
    if Track.Codec = '' then Line('codec_name=unknown')
    else Line('codec_name=' + Track.Codec);
    Line('codec_type=' + KINDS[Track.Kind]);
    case Track.Kind of
      tkVideo:
        begin
          Line('width=' + IntToStr(Track.Width));
          Line('height=' + IntToStr(Track.Height));
        end;
      tkAudio: Line('channels=' + IntToStr(Track.Channels));
      tkSubtitle: ; // nothing more
    end;
    // ffprobe leaves out 'und' (undetermined) too.
    if (Track.Language <> '') and (Track.Language <> 'und') then
      Line('TAG:language=' + Track.Language);
    Line('[/STREAM]');
  end;
  AProbe := sProbe;
  Result := True;
end;

function ProbeMKV(const AFileName: String; out AProbe: String): Boolean;
var
  Stream: TFileStream;
  Tracks: TMKVTracks;
begin
  AProbe := '';
  Result := False;
  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      Result := ReadMKVTracks(Stream, Tracks) and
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
