{ Filey - tcMP4Reader.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcMP4Reader;

{ Reading an MP4's tracks without ffprobe (uMP4Reader). The files are made
  here, in memory, box by box; damaged ones must be turned down, never
  raise an exception or hang. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uMKVEdit, uMKVReader,
  uMP4Reader, uVideoProbe;

type
  TMP4ReaderTests = class(TTestCase)
  private
    function Read(const AFile: String; out AProbe: String): Boolean;
    procedure CheckLabels(const AFile, ACodec, AHeight, AAudio, ASubs,
      ASubTracks: String);
    procedure CheckAudio(const AMessage, AAudio, ALabel: String);
  published
    procedure UsualFile;
    procedure MoovBeforeOrAfter;
    procedure LongBoxSizes;
    procedure ChannelsFromTheSettings;
    procedure DolbyChannels;
    procedure UnsureChannelsAreForFFprobe;
    procedure QuickTimeSound;
    procedure ChaptersAreNotSubtitles;
    procedure SoundListedFirst;
    procedure Languages;
    procedure UnknownCodecIsForFFprobe;
    procedure NotMP4;
    procedure CutShort;
    procedure Damaged;
    procedure MissingFile;
    procedure CacheReadsDirectly;
  end;

implementation

{ Building a file }

function Num(AValue: Int64; ABytes: Integer): String;
var
  i: Integer;
begin
  Result := StringOfChar(#0, ABytes);
  for i := ABytes downto 1 do
  begin
    Result[i] := Chr(AValue and $FF);
    AValue := AValue shr 8;
  end;
end;

function Zeros(ACount: Integer): String;
begin
  Result := StringOfChar(#0, ACount);
end;

function Box(const AKind, AData: String): String;
begin
  Result := Num(8 + Length(AData), 4) + AKind + AData;
end;

function Trak(AID: Integer; const AHandler, AFormat: String;
  const ALanguage: String = 'und'; const AMore: String = ''): String;
var
  iLanguage: Integer;
begin
  iLanguage := ((Ord(ALanguage[1]) - $60) shl 10) or
    ((Ord(ALanguage[2]) - $60) shl 5) or (Ord(ALanguage[3]) - $60);
  Result := Box('trak', Box('tkhd', Zeros(12) + Num(AID, 4) + Zeros(68)) +
    AMore + Box('mdia', Box('mdhd', Zeros(20) + Num(iLanguage, 2) +
    Zeros(2)) + Box('hdlr', Zeros(8) + AHandler + Zeros(13)) +
    Box('minf', Box('stbl', Box('stsd', Num(0, 4) + Num(1, 4) + AFormat)))));
end;

function Video(const AKind: String; AWidth, AHeight: Integer): String;
begin
  Result := Trak(1, 'vide', Box(AKind, Zeros(24) + Num(AWidth, 2) +
    Num(AHeight, 2) + Zeros(50) + Box('avcC', 'settings')));
end;

// The field for the channels always says 2, as in most real files.
function Sound(const AKind, ASettings: String): String;
begin
  Result := Trak(2, 'soun', Box(AKind, Zeros(16) + Num(2, 2) + Num(16, 2) +
    Zeros(8) + ASettings));
end;

function Esds(AObjectType: Integer; const ASettings: String): String;
begin
  // One length written the long way, as some programs do.
  Result := Box('esds', Zeros(4) + #3#$80#$80#$80 +
    Chr(20 + Length(ASettings)) + Zeros(3) +
    #4 + Chr(15 + Length(ASettings)) + Chr(AObjectType) + Zeros(12) +
    #5 + Chr(Length(ASettings)) + ASettings);
end;

// AAC-LC at 48 kHz: 5 bits of type, 4 of rate, 4 of channels.
function AAC(AChannels: Integer; ARate: Integer = 3;
  AType: Integer = 2): String;
begin
  Result := Sound('mp4a', Esds($40, Num((AType shl 11) or (ARate shl 7) or
    (AChannels shl 3), 2)));
end;

function Subs(AID: Integer; const ALanguage: String): String;
begin
  Result := Trak(AID, 'sbtl', Box('tx3g', Zeros(38)), ALanguage);
end;

function MP4(const ATraks: String): String;
begin
  Result := Box('ftyp', 'isom' + Zeros(4)) + Box('free', '') +
    Box('mdat', StringOfChar('x', 500)) +
    Box('moov', Box('mvhd', Zeros(100)) + ATraks + Box('udta', 'x'));
end;

{ TMP4ReaderTests }

function TMP4ReaderTests.Read(const AFile: String;
  out AProbe: String): Boolean;
var
  Stream: TStringStream;
  Tracks: TMKVTracks;
begin
  AProbe := '';
  Stream := TStringStream.Create(AFile);
  try
    Result := ReadMP4Tracks(Stream, Tracks) and
      MKVTracksToProbe(Tracks, AProbe);
  finally
    Stream.Free;
  end;
end;

procedure TMP4ReaderTests.CheckLabels(const AFile, ACodec, AHeight, AAudio,
  ASubs, ASubTracks: String);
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

// ALabel '?': left to ffprobe.
procedure TMP4ReaderTests.CheckAudio(const AMessage, AAudio, ALabel: String);
var
  sProbe: String;
begin
  if Read(MP4(Video('avc1', 1920, 1080) + AAudio), sProbe) then
    AssertEquals(AMessage, ALabel, ProbeLabels(sProbe, 'Show').AudioChan)
  else
    AssertEquals(AMessage, ALabel, '?');
end;

procedure TMP4ReaderTests.UsualFile;
begin
  CheckLabels(MP4(Video('avc1', 1920, 1080) + AAC(2)),
    'x264', '1080', '', '', '0:0');
  CheckLabels(MP4(Video('hvc1', 1280, 720) + AAC(6) + Subs(3, 'fra') +
    Subs(4, 'eng')), 'HEVC', '720', 'DD5.1', 'Subs', '2:2');
end;

procedure TMP4ReaderTests.MoovBeforeOrAfter;
var
  sMoov: String;
begin
  sMoov := Box('moov', Video('av01', 3840, 2160) + AAC(2));
  CheckLabels(Box('ftyp', 'isom') + sMoov + Box('mdat', 'x'),
    'AV1', '2160', '', '', '0:0');
  // Old QuickTime, with no ftyp.
  CheckLabels(Box('wide', '') + Box('mdat', 'x') + sMoov,
    'AV1', '2160', '', '', '0:0');
end;

procedure TMP4ReaderTests.LongBoxSizes;
var
  sMoov: String;
begin
  sMoov := Video('vp09', 1280, 720);
  // Eight-byte sizes, and then a last box that runs to the end.
  CheckLabels(Box('ftyp', 'isom') + Num(1, 4) + 'mdat' + Num(16 + 300, 8) +
    Zeros(300) + Num(0, 4) + 'moov' + sMoov, 'VP9', '720', '', '', '0:0');
end;

procedure TMP4ReaderTests.ChannelsFromTheSettings;
begin
  CheckAudio('mono', AAC(1), '1');
  CheckAudio('stereo', AAC(2), '');
  CheckAudio('5.1', AAC(6), 'DD5.1');
  CheckAudio('7.1', AAC(7), '8');
  CheckAudio('one that decodes to two', AAC(1, 3, 29), '');
end;

procedure TMP4ReaderTests.DolbyChannels;
begin
  // Rate 0, version 8, mode 7 (3/2) with a low-frequency channel.
  CheckAudio('AC-3', Sound('ac-3', Box('dac3', Num($103D00, 3))), 'DD5.1');
  // Mode 2 (2/0), without.
  CheckAudio('AC-3 stereo', Sound('ac-3', Box('dac3', Num($101000, 3))), '');
  CheckAudio('E-AC-3', Sound('ec-3',
    Box('dec3', Num($1400, 2) + Num($200F00, 3))), 'EAC3DD5.1');
  CheckAudio('E-AC-3 with more', Sound('ec-3',
    Box('dec3', Num($1400, 2) + Num($200F02, 3) + #0)), '?');
end;

procedure TMP4ReaderTests.UnsureChannelsAreForFFprobe;
begin
  CheckAudio('described in the sound', AAC(0), '?');
  CheckAudio('mono at 16 kHz may decode to stereo', AAC(1, 8), '?');
  CheckAudio('no settings', Sound('mp4a', ''), '?');
  CheckAudio('settings cut short', Sound('mp4a', Esds($40, #17)), '?');
end;

procedure TMP4ReaderTests.QuickTimeSound;
begin
  // Version 1: 16 more bytes, and the settings one box further in.
  CheckAudio('version 1', Trak(2, 'soun', Box('mp4a', Zeros(8) + Num(1, 2) +
    Zeros(18) + Zeros(16) + Box('wave', Box('frma', 'mp4a') +
    Esds($40, Num((2 shl 11) or (3 shl 7) or (6 shl 3), 2))))), 'DD5.1');
end;

procedure TMP4ReaderTests.ChaptersAreNotSubtitles;
begin
  // The video says tracks 5 and 6 are its chapters.
  CheckLabels(MP4(AAC(2) + Trak(1, 'vide', Box('avc1', Zeros(24) +
    Num(1920, 2) + Num(1080, 2) + Zeros(50)), 'und',
    Box('tref', Box('chap', Num(5, 4) + Num(6, 4)))) +
    Trak(5, 'text', Box('text', Zeros(40)), 'eng') +
    Trak(6, 'vide', Box('jpeg', Zeros(78)))),
    'x264', '1080', '', '', '0:0');
end;

procedure TMP4ReaderTests.SoundListedFirst;
begin
  CheckLabels(MP4(AAC(2) + Video('avc1', 1920, 1080)),
    'x264', '1080', '', '', '0:0');
end;

procedure TMP4ReaderTests.Languages;
var
  sProbe: String;
begin
  AssertTrue(Read(MP4(Video('avc1', 1920, 1080) + Subs(3, 'und') +
    Subs(4, 'deu')), sProbe));
  AssertTrue('three letters', Pos('TAG:language=deu', sProbe) > 0);
  AssertEquals('undetermined', 0, Pos('language=und', sProbe));
end;

procedure TMP4ReaderTests.UnknownCodecIsForFFprobe;
var
  sProbe: String;
begin
  AssertFalse('video', Read(MP4(Video('new1', 1920, 1080)), sProbe));
  AssertEquals('', sProbe);
  AssertFalse('encrypted', Read(MP4(Video('encv', 1920, 1080)), sProbe));
  AssertFalse('sound', Read(MP4(Video('avc1', 1920, 1080) +
    Sound('new1', '')), sProbe));
  AssertFalse('no size', Read(MP4(Video('avc1', 0, 0)), sProbe));
  AssertFalse('no tracks', Read(MP4(''), sProbe));
end;

procedure TMP4ReaderTests.NotMP4;
var
  sProbe: String;
begin
  AssertFalse('empty', Read('', sProbe));
  AssertFalse('zeros', Read(Zeros(1000), sProbe));
  AssertFalse('text', Read('just some text, long enough', sProbe));
  AssertFalse('no moov', Read(Box('ftyp', 'isom') + Box('mdat', 'x'),
    sProbe));
end;

procedure TMP4ReaderTests.CutShort;
var
  i: Integer;
  sFile, sProbe: String;
begin
  // moov is last here, so all of it is needed.
  sFile := MP4(Video('avc1', 1920, 1080) + AAC(6) + Subs(3, 'eng'));
  for i := 0 to Length(sFile) do
    AssertEquals(IntToStr(i), i = Length(sFile),
      Read(Copy(sFile, 1, i), sProbe));
end;

procedure TMP4ReaderTests.Damaged;
var
  c: Char;
  i: Integer;
  sBad, sFile, sProbe: String;
begin
  // Any byte wrong: it may still be read, but nothing may be raised.
  sFile := MP4(Video('avc1', 1920, 1080) + AAC(6) + Subs(3, 'eng'));
  for i := 1 to Length(sFile) do
    for c in [#0, #1, #$7F, #$80, #$FF] do
    begin
      sBad := sFile;
      sBad[i] := c;
      Read(sBad, sProbe);
    end;
end;

procedure TMP4ReaderTests.MissingFile;
var
  sProbe: String;
begin
  AssertFalse(ProbeMP4('/no/such/file.mp4', sProbe));
  AssertEquals('', sProbe);
end;

procedure TMP4ReaderTests.CacheReadsDirectly;
var
  Cache: TVideoProbeCache;
  F: TStringStream;
  sName, sOut: String;
begin
  sName := GetTempFileName(GetTempDir(False), 'fm4');
  F := TStringStream.Create(MP4(Video('avc1', 1920, 1080) + AAC(6)));
  Cache := TVideoProbeCache.Create;
  try
    F.SaveToFile(sName);
    Cache.Add(sName);
    AssertEquals('left for ffprobe', 0, Cache.ReadDirectly);
    AssertTrue('read', Cache.TryGet(sName, sOut));
    AssertEquals('DD5.1', ProbeLabels(sOut, 'Show').AudioChan);
  finally
    Cache.Free;
    F.Free;
    DeleteFile(sName);
  end;
end;

initialization
  RegisterTest(TMP4ReaderTests);
end.
