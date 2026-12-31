{ Filey - tcVideoProbe.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcVideoProbe;

{ What ffprobe's output adds to a new name (uVideoProbe.ProbeLabels), and
  the cache of outputs gathered for a drop of files (TVideoProbeCache).
  The cache's Run is tried with echo and false standing in for ffprobe,
  so only where they are (Unix). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uUtils, uRunEx, uVideoProbe;

type
  TVideoProbeTests = class(TTestCase)
  private
    function FakeProbe(const AFileName: String): TRunExCommand;
    procedure CheckLabels(const AProbe, AName, ACodec, AHeight, AAudio,
      ASubs: String);
  published
    procedure H264FullHDSurround;
    procedure LabelsTheNameHasAreLeftOut;
    procedure StereoIsNotLabelled;
    procedure MP3WinsOverChannels;
    procedure WideShowIsItsClass;
    procedure OtherChannelCounts;
    procedure NothingProbed;
    procedure CacheAddsEachPathOnce;
    procedure CacheMissesWhatWasNotRun;
    {$IFDEF UNIX}
    procedure CacheRunKeepsEachOutput;
    {$ENDIF}
  end;

implementation

// ffprobe -show_streams output, cut down: a video stream, then audio, then
// (optionally) subtitles.
function Probe(const AVideo, AWidth, AHeight, AAudio, AChannels: String;
  ASubs: Boolean = False): String;
begin
  Result := '[STREAM]' + LineEnding +
    'codec_name=' + AVideo + LineEnding +
    'width=' + AWidth + LineEnding +
    'height=' + AHeight + LineEnding +
    '[/STREAM]' + LineEnding + '[STREAM]' + LineEnding +
    'codec_name=' + AAudio + LineEnding +
    'channels=' + AChannels + LineEnding + '[/STREAM]' + LineEnding;
  if ASubs then
    Result := Result + '[STREAM]' + LineEnding + 'codec_name=subrip' +
      LineEnding + 'codec_long_name=SubRip subtitle' + LineEnding +
      'codec_type=subtitle' + LineEnding + '[/STREAM]' + LineEnding;
end;

procedure TVideoProbeTests.CheckLabels(const AProbe, AName, ACodec, AHeight,
  AAudio, ASubs: String);
var
  L: TProbeLabels;
begin
  L := ProbeLabels(AProbe, AName);
  AssertEquals('codec', ACodec, L.Codec);
  AssertEquals('height', AHeight, L.Height);
  AssertEquals('audio', AAudio, L.AudioChan);
  AssertEquals('subtitles', ASubs, L.Subtitles);
end;

procedure TVideoProbeTests.H264FullHDSurround;
begin
  CheckLabels(Probe('h264', '1920', '1080', 'eac3', '6', True),
    'Show - S01E01 - Pilot', 'x264', '1080', 'EAC3DD5.1', 'Subs');
end;

procedure TVideoProbeTests.LabelsTheNameHasAreLeftOut;
begin
  // Ignoring case.
  CheckLabels(Probe('h264', '1920', '1080', 'eac3', '6', True),
    'Show.S01E01.1080p.X264.EAC3DD5.1.subs', '', '', '', '');
end;

procedure TVideoProbeTests.StereoIsNotLabelled;
begin
  CheckLabels(Probe('hevc', '1280', '720', 'aac', '2'), 'Show',
    'HEVC', '720', '', '');
end;

procedure TVideoProbeTests.MP3WinsOverChannels;
begin
  CheckLabels(Probe('mpeg4', '720', '576', 'mp3', '6'), 'Show',
    'MPEG4', '576', 'MP3', '');
end;

procedure TVideoProbeTests.WideShowIsItsClass;
begin
  CheckLabels(Probe('h264', '1920', '960', 'aac', '2'), 'Show',
    'x264', '1080', '', '');
end;

procedure TVideoProbeTests.OtherChannelCounts;
begin
  CheckLabels(Probe('hevc', '3840', '2160', 'truehd', '8'), 'Show',
    'HEVC', '2160', '8', '');
  CheckLabels(Probe('h264', '1280', '720', 'ac3', '6'), 'Show',
    'x264', '720', 'DD5.1', '');
end;

procedure TVideoProbeTests.NothingProbed;
begin
  CheckLabels('', 'Show', '', '', '', '');
end;

procedure TVideoProbeTests.CacheAddsEachPathOnce;
var
  Cache: TVideoProbeCache;
begin
  Cache := TVideoProbeCache.Create;
  try
    Cache.Add('/v/a.mkv');
    Cache.Add('/v/b.mkv');
    Cache.Add('/v/a.mkv');
    // Matched exactly: another case is another path.
    Cache.Add('/v/A.mkv');
    AssertEquals(3, Cache.Count);
  finally
    Cache.Free;
  end;
end;

procedure TVideoProbeTests.CacheMissesWhatWasNotRun;
var
  Cache: TVideoProbeCache;
  sOut: String;
begin
  Cache := TVideoProbeCache.Create;
  try
    Cache.Add('/v/a.mkv');
    AssertFalse('not run yet', Cache.TryGet('/v/a.mkv', sOut));
    AssertEquals('', sOut);
    AssertFalse('never added', Cache.TryGet('/v/z.mkv', sOut));
  finally
    Cache.Free;
  end;
end;

function TVideoProbeTests.FakeProbe(const AFileName: String): TRunExCommand;
begin
  if ExtractFileName(AFileName) = 'broken.mkv' then
    Result := RunExCommand('', '/bin/false', [])
  else
    Result := RunExCommand('', '/bin/echo', ['probed ' + AFileName]);
end;

{$IFDEF UNIX}
procedure TVideoProbeTests.CacheRunKeepsEachOutput;
var
  Cache: TVideoProbeCache;
  i: Integer;
  sOut: String;
begin
  Cache := TVideoProbeCache.Create;
  try
    for i := 1 to 5 do Cache.Add(Format('/v/%d.mkv', [i]));
    Cache.Add('/v/broken.mkv');
    Cache.Run(@FakeProbe);
    for i := 1 to 5 do
    begin
      AssertTrue(IntToStr(i), Cache.TryGet(Format('/v/%d.mkv', [i]), sOut));
      AssertEquals(Format('probed /v/%d.mkv', [i]), Trim(sOut));
    end;
    AssertFalse('no output is a miss', Cache.TryGet('/v/broken.mkv', sOut));
  finally
    Cache.Free;
  end;
end;
{$ENDIF}

initialization
  RegisterTest(TVideoProbeTests);
end.
