{ Filey - tcMKVReader.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcMKVReader;

{ Reading a Matroska file's tracks without ffprobe (uMKVReader). The files
  are made here, in memory, element by element; damaged ones must be turned
  down, never raise an exception or hang. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uMKVEdit, uMKVReader, uRunEx,
  uVideoProbe;

type
  TMKVReaderTests = class(TTestCase)
  private
    function FakeProbe(const AFileName: String): TRunExCommand;
    function Read(const AFile: RawByteString; out AProbe: String): Boolean;
    procedure CheckLabels(const AFile: RawByteString; const ACodec, AHeight,
      AAudio, ASubs, ASubTracks: String);
  published
    procedure UsualFile;
    procedure SubtitlesListedFirst;
    procedure MissingChannelsMeansMono;
    procedure MissingLanguageMeansEnglish;
    procedure BCP47LanguageWins;
    procedure OtherTracksAreLeftOut;
    procedure CodecInPrivateData;
    procedure TracksAfterTheVideo;
    procedure SegmentOfUnknownSize;
    procedure UnknownCodecIsForFFprobe;
    procedure UnknownSubtitlesStillCount;
    procedure NotMatroska;
    procedure CutShort;
    procedure Damaged;
    procedure MissingFile;
    procedure CacheReadsDirectly;
  end;

implementation

{ Building a file }

function BigEndian(AValue: QWord; ABytes: Integer): RawByteString;
var
  i: Integer;
begin
  Result := '';
  SetLength(Result, ABytes);
  for i := ABytes downto 1 do
  begin
    Result[i] := AnsiChar(AValue and $FF);
    AValue := AValue shr 8;
  end;
end;

function IDBytes(AID: Cardinal): RawByteString;
begin
  if AID > $FFFFFF then Result := BigEndian(AID, 4)
  else if AID > $FFFF then Result := BigEndian(AID, 3)
  else if AID > $FF then Result := BigEndian(AID, 2)
  else Result := BigEndian(AID, 1);
end;

// An element, its size in the shortest form for small ones and in the
// eight-byte form for the rest, so both are read.
function El(AID: Cardinal; const AData: RawByteString): RawByteString;
begin
  if Length(AData) < 127 then
    Result := IDBytes(AID) + BigEndian($80 or Length(AData), 1) + AData
  else
    Result := IDBytes(AID) + BigEndian(QWord($0100000000000000) or
      QWord(Length(AData)), 8) + AData;
end;

function Num(AID: Cardinal; AValue: QWord): RawByteString;
begin
  if AValue > $FF then Result := El(AID, BigEndian(AValue, 2))
  else Result := El(AID, BigEndian(AValue, 1));
end;

function Track(AType: Integer; const ACodec: RawByteString;
  const AMore: RawByteString = ''): RawByteString;
begin
  Result := El($AE, Num($D7, 1) + Num($83, AType) + El($86, ACodec) + AMore);
end;

function Video(const ACodec: RawByteString; AWidth, AHeight: Integer;
  const AMore: RawByteString = ''): RawByteString;
begin
  Result := Track(1, ACodec, AMore +
    El($E0, Num($B0, AWidth) + Num($BA, AHeight)));
end;

function Audio(const ACodec: RawByteString; AChannels: Integer): RawByteString;
begin
  Result := Track(2, ACodec, El($E1, Num($9F, AChannels)));
end;

function Subs(const ACodec, ALanguage: RawByteString): RawByteString;
begin
  Result := Track(17, ACodec, El($22B59C, ALanguage));
end;

function Header(const ADocType: RawByteString = 'matroska'): RawByteString;
begin
  Result := El($1A45DFA3, Num($4286, 1) + El($4282, ADocType));
end;

function MKV(const ATracks: RawByteString): RawByteString;
begin
  // Void, Info, then Tracks, then a Cluster.
  Result := Header + El($18538067, El($EC, StringOfChar(#0, 200)) +
    El($1549A966, Num($2AD7B1, 1000)) + El($1654AE6B, ATracks) +
    El($1F43B675, StringOfChar('x', 300)));
end;

function UsualTracks: RawByteString;
begin
  Result := Video('V_MPEG4/ISO/AVC', 1920, 1080) + Audio('A_EAC3', 6) +
    Subs('S_TEXT/UTF8', 'fre') + Subs('S_TEXT/UTF8', 'eng');
end;

{ TMKVReaderTests }

// echo standing in for ffprobe, where there is one.
function TMKVReaderTests.FakeProbe(const AFileName: String): TRunExCommand;
begin
  Result := RunExCommand('', '/bin/echo', ['probed ' + AFileName]);
end;

function TMKVReaderTests.Read(const AFile: RawByteString;
  out AProbe: String): Boolean;
var
  Stream: TMemoryStream;
  Tracks: TMKVTracks;
begin
  AProbe := '';
  Stream := TMemoryStream.Create;
  try
    if AFile <> '' then Stream.WriteBuffer(AFile[1], Length(AFile));
    Result := ReadMKVTracks(Stream, Tracks) and
      MKVTracksToProbe(Tracks, AProbe);
  finally
    Stream.Free;
  end;
end;

procedure TMKVReaderTests.CheckLabels(const AFile: RawByteString;
  const ACodec, AHeight, AAudio, ASubs, ASubTracks: String);
var
  L: TProbeLabels;
  sProbe: String;
begin
  AssertTrue('read', Read(AFile, sProbe));
  L := ProbeLabels(sProbe, 'Show');
  AssertEquals('codec', ACodec, L.Codec);
  AssertEquals('height', AHeight, L.Height);
  AssertEquals('audio', AAudio, L.AudioChan);
  AssertEquals('subtitles', ASubs, L.Subtitles);
  AssertEquals('subtitle tracks', ASubTracks, SubTracksFromProbe(sProbe));
end;

procedure TMKVReaderTests.UsualFile;
begin
  CheckLabels(MKV(UsualTracks), 'x264', '1080', 'EAC3DD5.1', 'Subs', '2:2');
end;

procedure TMKVReaderTests.SubtitlesListedFirst;
begin
  // ffprobe's own order made the codec 'SUBRIP' and the height 'N/A'.
  CheckLabels(MKV(Subs('S_TEXT/UTF8', 'eng') + Audio('A_AAC', 2) +
    Video('V_MPEGH/ISO/HEVC', 1280, 720)), 'HEVC', '720', '', 'Subs', '1:1');
end;

procedure TMKVReaderTests.MissingChannelsMeansMono;
begin
  CheckLabels(MKV(Video('V_VP9', 1280, 720) +
    Track(2, 'A_FLAC', El($E1, ''))), 'VP9', '720', '1', '', '0:0');
end;

procedure TMKVReaderTests.MissingLanguageMeansEnglish;
begin
  CheckLabels(MKV(Video('V_AV1', 1280, 720) + Subs('S_HDMV/PGS', 'und') +
    Track(17, 'S_TEXT/ASS')), 'AV1', '720', '', 'Subs', '2:2');
end;

procedure TMKVReaderTests.BCP47LanguageWins;
begin
  CheckLabels(MKV(Video('V_AV1', 1280, 720) +
    Track(17, 'S_VOBSUB', El($22B59C, 'und') + El($22B59D, 'en-GB'))),
    'AV1', '720', '', 'Subs', '1:1');
end;

procedure TMKVReaderTests.OtherTracksAreLeftOut;
begin
  // A menu's buttons, with a codec of their own.
  CheckLabels(MKV(Track(18, 'B_VOBBTN') + UsualTracks),
    'x264', '1080', 'EAC3DD5.1', 'Subs', '2:2');
end;

procedure TMKVReaderTests.CodecInPrivateData;
begin
  // The FourCC, and the wave format tag, of what was once an AVI.
  CheckLabels(MKV(Video('V_MS/VFW/FOURCC', 720, 576,
    El($63A2, StringOfChar(#0, 16) + 'XVID' + StringOfChar(#0, 20))) +
    Track(2, 'A_MS/ACM', El($63A2, #$55#0#2#0) + El($E1, Num($9F, 2)))),
    'MPEG4', '576', 'MP3', '', '0:0');
end;

procedure TMKVReaderTests.TracksAfterTheVideo;
var
  sCluster, sHead: RawByteString;

  function SeekHead(APos: Integer): RawByteString;
  begin
    Result := El($114D9B74, El($4DBB, El($53AB, IDBytes($1654AE6B)) +
      El($53AC, BigEndian(APos, 4))));
  end;

begin
  sCluster := El($1F43B675, StringOfChar('x', 5000));
  sHead := SeekHead(Length(SeekHead(0)) + Length(sCluster));
  CheckLabels(Header + El($18538067, sHead + sCluster +
    El($1654AE6B, UsualTracks)), 'x264', '1080', 'EAC3DD5.1', 'Subs', '2:2');
end;

procedure TMKVReaderTests.SegmentOfUnknownSize;
begin
  CheckLabels(Header('webm') + IDBytes($18538067) +
    BigEndian(QWord($01FFFFFFFFFFFFFF), 8) + El($1654AE6B, UsualTracks),
    'x264', '1080', 'EAC3DD5.1', 'Subs', '2:2');
end;

procedure TMKVReaderTests.UnknownCodecIsForFFprobe;
var
  sProbe: String;
begin
  AssertFalse('video', Read(MKV(Video('V_NEW', 1920, 1080)), sProbe));
  AssertEquals('', sProbe);
  AssertFalse('audio', Read(MKV(Video('V_AV1', 1920, 1080) +
    Audio('A_NEW', 2)), sProbe));
  AssertFalse('no size', Read(MKV(Track(1, 'V_AV1')), sProbe));
  AssertFalse('no tracks', Read(MKV(''), sProbe));
end;

procedure TMKVReaderTests.UnknownSubtitlesStillCount;
begin
  CheckLabels(MKV(Video('V_AV1', 1920, 1080) + Subs('S_NEW', 'eng')),
    'AV1', '1080', '', 'Subs', '1:1');
end;

procedure TMKVReaderTests.NotMatroska;
var
  sProbe: String;
begin
  AssertFalse('empty', Read('', sProbe));
  AssertFalse('zeros', Read(StringOfChar(#0, 1000), sProbe));
  AssertFalse('MP4', Read(#0#0#0#$20'ftypisom' + StringOfChar(#0, 90), sProbe));
  AssertFalse('other EBML', Read(Header('other') +
    El($18538067, El($1654AE6B, UsualTracks)), sProbe));
end;

procedure TMKVReaderTests.CutShort;
var
  i, iTracksEnd: Integer;
  sFile, sProbe: String;
begin
  // Everything up to the end of Tracks is needed, and nothing after it.
  sFile := MKV(UsualTracks);
  iTracksEnd := Pos(IDBytes($1F43B675), sFile) - 1;
  for i := 0 to Length(sFile) do
    AssertEquals(IntToStr(i), i >= iTracksEnd,
      Read(Copy(sFile, 1, i), sProbe));
end;

procedure TMKVReaderTests.Damaged;
var
  c: Char;
  i: Integer;
  sBad, sFile, sProbe: String;
begin
  // Any byte wrong: it may still be read, but nothing may be raised.
  sFile := MKV(UsualTracks);
  for i := 1 to Length(sFile) do
    for c in [#0, #1, #$7F, #$80, #$FF] do
    begin
      sBad := sFile;
      sBad[i] := c;
      Read(sBad, sProbe);
    end;
end;

procedure TMKVReaderTests.MissingFile;
var
  sProbe: String;
begin
  AssertFalse(ProbeMKV('/no/such/file.mkv', sProbe));
  AssertEquals('', sProbe);
end;

procedure TMKVReaderTests.CacheReadsDirectly;
var
  Cache: TVideoProbeCache;
  F: TFileStream;
  sFile, sName, sOut: String;
begin
  sName := GetTempFileName(GetTempDir(False), 'fmk');
  sFile := MKV(UsualTracks);
  F := TFileStream.Create(sName, fmCreate);
  try
    F.WriteBuffer(sFile[1], Length(sFile));
  finally
    F.Free;
  end;
  Cache := TVideoProbeCache.Create;
  try
    Cache.Add('/no/such/file.mp4');
    Cache.Add(sName);
    AssertEquals('left for ffprobe', 1, Cache.ReadDirectly);
    AssertTrue('read', Cache.TryGet(sName, sOut));
    AssertEquals('2:2', SubTracksFromProbe(sOut));
    AssertFalse('not read', Cache.TryGet('/no/such/file.mp4', sOut));
    {$IFDEF UNIX}
    // ffprobe is run for what is left, and only that.
    Cache.Run(@FakeProbe);
    AssertTrue('probed', Cache.TryGet('/no/such/file.mp4', sOut));
    AssertEquals('probed /no/such/file.mp4', Trim(sOut));
    AssertTrue('kept', Cache.TryGet(sName, sOut));
    AssertEquals('2:2', SubTracksFromProbe(sOut));
    {$ENDIF}
  finally
    Cache.Free;
    DeleteFile(sName);
  end;
end;

initialization
  RegisterTest(TMKVReaderTests);
end.
