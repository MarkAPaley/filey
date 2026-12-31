{ Filey - tcMKVEdit.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcMKVEdit;

{ What a renamed MKV is given (uMKVEdit): its subtitle tracks read from
  ffprobe's and mkvmerge's output, the mkvpropedit arguments made from
  them, and the queue a rename run collects. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uMKVEdit;

type
  TMKVEditTests = class(TTestCase)
  published
    procedure EnglishTags;
    procedure ProbeFindsSecondSubtitleEnglish;
    procedure ProbeWithNoListing;
    procedure ProbeWithoutSubtitles;
    procedure ArgsFromProbedTracks;
    procedure ArgsFromBadValue;
    procedure ArgsFromMKVMergeListing;
    procedure ArgsFromNonJSON;
    procedure ParamsKeepAwkwardNames;
    procedure ParamsWithoutTags;
    procedure QueueFlushesOutsideBatch;
    procedure QueueWaitsForOutermostBatch;
    procedure ProbedTracksTakenOnce;
  end;

implementation

const
  // ffprobe -show_streams, trimmed: video, French subtitles, English
  // subtitles, with Windows line ends.
  PROBE_TWO_SUBS =
    '[STREAM]'#13#10'codec_type=video'#13#10'[/STREAM]'#13#10 +
    '[STREAM]'#13#10'codec_type=subtitle'#13#10'TAG:language=fre'#13#10 +
    '[/STREAM]'#13#10 +
    '[STREAM]'#13#10'codec_type=subtitle'#13#10'TAG:language=eng'#13#10 +
    '[/STREAM]'#13#10;

  OFF = ' --set flag-default=0 --set flag-forced=0';
  ON_ = ' --set flag-default=1 --set flag-forced=1';

function Job(const AFileName, AGroup: String): TMKVEditJob;
begin
  Result := Default(TMKVEditJob);
  Result.Dir := '/videos/';
  Result.FileName := AFileName;
  Result.Group := AGroup;
end;

procedure TMKVEditTests.EnglishTags;
begin
  AssertTrue('eng', IsEnglishLanguageTag('eng'));
  AssertTrue('en', IsEnglishLanguageTag(' EN '));
  AssertTrue('en-US', IsEnglishLanguageTag('en-US'));
  AssertFalse('fre', IsEnglishLanguageTag('fre'));
  AssertFalse('empty', IsEnglishLanguageTag(''));
end;

procedure TMKVEditTests.ProbeFindsSecondSubtitleEnglish;
begin
  AssertEquals('2:2', SubTracksFromProbe(PROBE_TWO_SUBS));
end;

procedure TMKVEditTests.ProbeWithNoListing;
begin
  AssertEquals('nothing', '', SubTracksFromProbe(''));
  AssertEquals('an error message', '',
    SubTracksFromProbe('ffprobe: No such file or directory'));
end;

procedure TMKVEditTests.ProbeWithoutSubtitles;
begin
  AssertEquals('0:0', SubTracksFromProbe(
    '[STREAM]'#10'codec_type=video'#10'[/STREAM]'#10));
end;

procedure TMKVEditTests.ArgsFromProbedTracks;
var
  s: String;
begin
  AssertTrue(TrySubtitleFlagArgsFromSubTracks('2:2', s));
  AssertEquals(' --edit track:s1' + OFF + ' --edit track:s2' + ON_, s);
  AssertTrue('no subtitles: nothing to do',
    TrySubtitleFlagArgsFromSubTracks('0:0', s));
  AssertEquals('', s);
end;

procedure TMKVEditTests.ArgsFromBadValue;
var
  s: String;
begin
  AssertFalse('not probed', TrySubtitleFlagArgsFromSubTracks('', s));
  AssertFalse('English past the end', TrySubtitleFlagArgsFromSubTracks('1:2', s));
  AssertFalse('not numbers', TrySubtitleFlagArgsFromSubTracks('a:b', s));
  AssertEquals('', s);
end;

procedure TMKVEditTests.ArgsFromMKVMergeListing;
const
  JSON = '{"tracks":[' +
    '{"id":0,"type":"video"},' +
    '{"id":1,"type":"subtitles","properties":{"language":"fre"}},' +
    '{"id":2,"type":"subtitles","properties":{"language":"und",' +
    '"language_ietf":"en-GB"}},' +
    '{"type":"subtitles"}]}'; // no id: left out
begin
  // mkvmerge's ids are 0-based, mkvpropedit's track numbers 1-based.
  AssertEquals(' --edit track:@2' + OFF + ' --edit track:@3' + ON_,
    SubtitleFlagArgsFromJSON(JSON));
end;

procedure TMKVEditTests.ArgsFromNonJSON;
begin
  AssertEquals('empty', '', SubtitleFlagArgsFromJSON(''));
  AssertEquals('error text', '',
    SubtitleFlagArgsFromJSON('Error: the file could not be opened'));
  AssertEquals('no tracks', '', SubtitleFlagArgsFromJSON('{"x":1}'));
end;

procedure TMKVEditTests.ParamsKeepAwkwardNames;
var
  P: TStringArray;
begin
  P := MKVPropEditParams(Job('It''s "Fine" S01E01.mkv', 'GRP'),
    ' --edit track:s1' + ON_, '/cfg/tags_0.xml');
  AssertEquals(13, Length(P));
  AssertEquals('file, as given', 'It''s "Fine" S01E01.mkv', P[0]);
  AssertEquals('--edit', P[1]);
  AssertEquals('track:s1', P[2]);
  AssertEquals('flag-forced=1', P[6]);
  AssertEquals('-e', P[7]);
  AssertEquals('title=It''s "Fine" S01E01.mkv', P[10]);
  AssertEquals('--tags', P[11]);
  AssertEquals('global:/cfg/tags_0.xml', P[12]);
end;

procedure TMKVEditTests.ParamsWithoutTags;
var
  P: TStringArray;
begin
  P := MKVPropEditParams(Job('a.mkv', ''), '', '');
  AssertEquals(5, Length(P));
  AssertEquals('a.mkv', P[0]);
  AssertEquals('title=a.mkv', P[4]);
end;

procedure TMKVEditTests.QueueFlushesOutsideBatch;
var
  Q: TMKVEditQueue;
begin
  Q := TMKVEditQueue.Create;
  try
    AssertTrue('no batch: edit now', Q.Add(Job('a.mkv', '')));
    AssertEquals(1, Q.Count);
    AssertEquals('a.mkv', Q.TakeAll[0].FileName);
    AssertEquals('taken', 0, Q.Count);
  finally
    Q.Free;
  end;
end;

procedure TMKVEditTests.QueueWaitsForOutermostBatch;
var
  Q: TMKVEditQueue;
  Jobs: TMKVEditJobs;
begin
  Q := TMKVEditQueue.Create;
  try
    Q.BeginBatch;
    Q.BeginBatch;
    AssertFalse('in a batch: wait', Q.Add(Job('a.mkv', '')));
    AssertFalse(Q.Add(Job('b.mkv', '')));
    AssertFalse('inner batch ended', Q.EndBatch);
    AssertTrue('outer batch ended', Q.EndBatch);
    AssertTrue('an extra end does no harm', Q.EndBatch);
    Jobs := Q.TakeAll;
    AssertEquals(2, Length(Jobs));
    AssertEquals('in order', 'b.mkv', Jobs[1].FileName);
  finally
    Q.Free;
  end;
end;

procedure TMKVEditTests.ProbedTracksTakenOnce;
var
  Q: TMKVEditQueue;
begin
  Q := TMKVEditQueue.Create;
  try
    Q.RememberProbe('/videos/a.mkv', PROBE_TWO_SUBS);
    AssertEquals('never probed', '', Q.TakeProbedSubTracks('/videos/b.mkv'));
    // The same file by another spelling of its path.
    AssertEquals('2:2', Q.TakeProbedSubTracks('/videos/./a.mkv'));
    AssertEquals('only once', '', Q.TakeProbedSubTracks('/videos/a.mkv'));
  finally
    Q.Free;
  end;
end;

initialization
  RegisterTest(TMKVEditTests);

end.
