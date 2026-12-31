{ Filey - tcMKVWriter.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcMKVWriter;

{ Changing an MKV without mkvpropedit (uMKVWriter): small files made here,
  in memory, with each kind of layout. Whatever happens, the video must
  stay where and what it was, and a file that can't be changed must be left
  exactly as it was - also when writing fails half way. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uMatroska, uMKVEdit, uMKVReader,
  uMKVWriter;

type
  TMKVWriterTests = class(TTestCase)
  private
    // What Edited last produced.
    FFile, FWhy: String;
    // Edits AFile; checks that its video is untouched and that doing it
    // again changes nothing. FFile is the result.
    function Edited(const AFile, ATitle, AGroup: String): Boolean;
    procedure CheckLeftAlone(const AMessage, AFile, AWhy: String);
    // A part of FFile, found through its SeekHead, or anywhere in front.
    function Part(AID: Cardinal; const AFile: String): String;
  published
    procedure TitleFlagsAndGroup;
    procedure NothingToDo;
    procedure OtherTagsAreKept;
    procedure FirstEnglishTrackOnly;
    procedure NoEnglishTrackClearsAll;
    procedure TagsAtTheEnd;
    procedure NoRoomAtTheFront;
    procedure EveryAmountOfRoom;
    procedure ChecksumsAreRenewed;
    procedure NoSeekHead;
    procedure LeftAlone;
    procedure FailedWriteIsPutBack;
    procedure Damaged;
    procedure ARealFile;
    procedure MissingFile;
  end;

// A small MKV with one English subtitle track, for other tests.
function SampleMKV: String;

implementation

const
  VIDEO = 'the video itself, not to be touched';

type
  // A stream whose writing fails after so many writes, once.
  TFailingStream = class(TMemoryStream)
  public
    WritesLeft: Integer;
    function Write(const Buffer; Count: LongInt): LongInt; override;
  end;

function TFailingStream.Write(const Buffer; Count: LongInt): LongInt;
begin
  Dec(WritesLeft);
  if WritesLeft = 0 then
  begin
    // Half of it gets there, and then nothing more, as on a full disk.
    inherited Write(Buffer, Count div 2);
    Exit(0);
  end;
  Result := inherited Write(Buffer, Count);
end;

{ Building a file }

function S(const AData: TBytes): String;
begin
  Result := '';
  SetLength(Result, Length(AData));
  if Length(AData) > 0 then Move(AData[0], Result[1], Length(AData));
end;

function B(const AData: String): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(AData));
  if AData <> '' then Move(AData[1], Result[0], Length(AData));
end;

function El(AID: Cardinal; const AData: String): String;
begin
  Result := S(MakeElement(AID, B(AData)));
end;

function Num(AID: Cardinal; AValue: Int64; ABytes: Integer = 1): String;
begin
  Result := S(MakeUInt(AID, AValue, ABytes));
end;

function Room(ABytes: Integer): String;
begin
  Result := S(MakeVoid(ABytes));
end;

function Info(const ATitle: String = 'Old title'): String;
begin
  Result := El(ID_INFO, Num($2AD7B1, 1000000, 3) + El(ID_TITLE, ATitle));
end;

function Sub(const ALanguage: String; const AFlags: String = ''): String;
begin
  Result := El(ID_TRACKENTRY, Num(ID_TRACKTYPE, 17) +
    El(ID_CODECID, 'S_TEXT/UTF8') + AFlags + El(ID_LANGUAGE, ALanguage));
end;

function Tracks(const ASubs: String): String;
begin
  Result := El(ID_TRACKS, El(ID_TRACKENTRY, Num(ID_TRACKTYPE, 1) +
    El(ID_CODECID, 'V_AV1') + El(ID_VIDEO, Num(ID_PIXELWIDTH, 1280, 2) +
    Num(ID_PIXELHEIGHT, 720, 2))) + ASubs);
end;

function Tag(const ATargets, AName, AValue: String): String;
begin
  Result := El(ID_TAG, El(ID_TARGETS, ATargets) + El(ID_SIMPLETAG,
    El(ID_TAGNAME, AName) + El(ID_TAGSTRING, AValue)));
end;

function Segment(const AData: String): String;
begin
  Result := El(ID_EBML, El(ID_DOCTYPE, 'matroska')) +
    S(MakeElement(ID_SEGMENT, B(AData), 8));
end;

// Its elements in order; the SeekHead, put first, lists all but the Voids
// and Clusters. The video goes in between.
function MKV(const AFront, ABack: array of String;
  ARoom: Integer = 0): String;
var
  iPos, iPass: Integer;
  sHead, sParts, sSeek: String;

  procedure Add(const APart: String);
  var
    Element: TEBMLElement;
    Stream: TMemoryStream;
  begin
    if APart = '' then Exit;
    Stream := TMemoryStream.Create;
    try
      Stream.WriteBuffer(APart[1], Length(APart));
      ReadElementAt(Stream, 0, Element);
    finally
      Stream.Free;
    end;
    if (Element.ID <> ID_VOID) and (Element.ID <> ID_CLUSTER) then
      sSeek := sSeek + El(ID_SEEK, Num(ID_SEEKID, Element.ID, 4) +
        Num(ID_SEEKPOSITION, iPos, 4));
    Inc(iPos, Length(APart));
    sParts := sParts + APart;
  end;

var
  sPart: String;
begin
  sHead := '';
  // Twice: the first time only for the SeekHead's length.
  for iPass := 1 to 2 do
  begin
    iPos := Length(sHead);
    sParts := '';
    sSeek := '';
    for sPart in AFront do Add(sPart);
    if ARoom > 0 then Add(Room(ARoom));
    Add(El(ID_CLUSTER, VIDEO));
    for sPart in ABack do Add(sPart);
    sHead := El(ID_SEEKHEAD, sSeek);
  end;
  Result := Segment(sHead + sParts);
end;

function SampleMKV: String;
begin
  Result := MKV([Info, Tracks(Sub('eng'))], [], 200);
end;

{ TMKVWriterTests }

function TMKVWriterTests.Edited(const AFile, ATitle, AGroup: String): Boolean;
var
  Patches: TMKVPatches;
  Stream: TStringStream;
begin
  Stream := TStringStream.Create(AFile);
  try
    Result := EditMKVStream(Stream, ATitle, AGroup, FWhy);
    FFile := Stream.DataString;
    AssertEquals('the video hasn''t moved', Pos(VIDEO, AFile),
      Pos(VIDEO, FFile));
    if not Result then
      AssertTrue('as it was', FFile = AFile)
    else
    begin
      AssertTrue('again', PlanMKVEdit(Stream, ATitle, AGroup, Patches, FWhy));
      AssertEquals('nothing left to do', 0, Length(Patches));
    end;
  finally
    Stream.Free;
  end;
end;

procedure TMKVWriterTests.CheckLeftAlone(const AMessage, AFile, AWhy: String);
begin
  AssertFalse(AMessage, Edited(AFile, 'New.mkv', 'GRP'));
  AssertEquals(AMessage, AWhy, FWhy);
end;

function TMKVWriterTests.Part(AID: Cardinal; const AFile: String): String;
var
  Data: TBytes;
  Element, Segm: TEBMLElement;
  i, k: Integer;
  iPos: Int64;
  sSeek: String;
  Stream: TStringStream;
begin
  Result := '';
  Stream := TStringStream.Create(AFile);
  try
    AssertTrue(FindSegment(Stream, Segm));
    AssertEquals('the Segment ends with the file', Length(AFile),
      Segm.Start + Segm.Size);
    iPos := Segm.Start;
    // By its SeekHead entry, if there is one.
    sSeek := Num(ID_SEEKID, AID, 4) + #$53#$AC;
    i := Pos(sSeek, AFile);
    if i > 0 then
    begin
      Inc(i, Length(sSeek));
      iPos := 0;
      for k := 1 to Ord(AFile[i]) and $7F do
        iPos := (iPos shl 8) or Ord(AFile[i + k]);
      Inc(iPos, Segm.Start);
    end;
    while ReadElementAt(Stream, iPos, Element) and (Element.ID <> AID) do
    begin
      AssertTrue('listed at the wrong place', i = 0);
      iPos := Element.Start + Element.Size;
    end;
    if Element.ID <> AID then Exit;
    AssertTrue(LoadElement(Stream, Element, Data));
    Result := S(Data);
  finally
    Stream.Free;
  end;
end;

procedure TMKVWriterTests.TitleFlagsAndGroup;
var
  sFile: String;
begin
  sFile := MKV([Info, Tracks(Sub('eng'))], [], 300);
  AssertTrue(FWhy, Edited(sFile, 'New name.mkv', 'GRP'));
  AssertEquals('same size', Length(sFile), Length(FFile));
  AssertTrue('title', Pos(El(ID_TITLE, 'New name.mkv'),
    Part(ID_INFO, FFile)) > 0);
  AssertEquals('no old title', 0, Pos('Old title', FFile));
  AssertTrue('forced', Pos(Num(ID_FLAGFORCED, 1), Part(ID_TRACKS, FFile)) > 0);
  AssertEquals('group', Tag(Num(ID_TARGETTYPEVALUE, 50), 'ENCODED_BY', 'GRP'),
    Part(ID_TAGS, FFile));
end;

procedure TMKVWriterTests.NothingToDo;
var
  sFile: String;
begin
  sFile := MKV([Info('Name.mkv'), Tracks('')], [], 100);
  AssertTrue(FWhy, Edited(sFile, 'Name.mkv', ''));
  AssertTrue('not a byte changed', FFile = sFile);
end;

procedure TMKVWriterTests.OtherTagsAreKept;
var
  sTags: String;
begin
  sTags := Tag('', 'COMMENT', 'kept') + Tag(Num(ID_TAGTRACKUID, 7),
    'ENCODED_BY', 'the track''s own') + Tag('', 'encoded_by', 'old group');
  AssertTrue(FWhy, Edited(MKV([Info, Tracks('')], [El(ID_TAGS, sTags)], 100),
    'New.mkv', 'GRP'));
  AssertEquals(Tag('', 'COMMENT', 'kept') + Tag(Num(ID_TAGTRACKUID, 7),
    'ENCODED_BY', 'the track''s own') +
    Tag(Num(ID_TARGETTYPEVALUE, 50), 'ENCODED_BY', 'GRP'),
    Part(ID_TAGS, FFile));
end;

procedure TMKVWriterTests.FirstEnglishTrackOnly;
begin
  AssertTrue(FWhy, Edited(MKV([Info, Tracks(Sub('fre') + Sub('eng') +
    Sub('eng', Num(ID_FLAGDEFAULT, 1) + Num(ID_FLAGFORCED, 1)))], [], 100),
    'New.mkv', ''));
  AssertTrue(Pos(
    El(ID_TRACKENTRY, Num(ID_TRACKTYPE, 17) + El(ID_CODECID, 'S_TEXT/UTF8') +
      El(ID_LANGUAGE, 'fre') + Num(ID_FLAGDEFAULT, 0)) +
    El(ID_TRACKENTRY, Num(ID_TRACKTYPE, 17) + El(ID_CODECID, 'S_TEXT/UTF8') +
      El(ID_LANGUAGE, 'eng') + Num(ID_FLAGFORCED, 1)) +
    El(ID_TRACKENTRY, Num(ID_TRACKTYPE, 17) + El(ID_CODECID, 'S_TEXT/UTF8') +
      El(ID_LANGUAGE, 'eng') + Num(ID_FLAGDEFAULT, 0)),
    Part(ID_TRACKS, FFile)) > 0);
end;

procedure TMKVWriterTests.NoEnglishTrackClearsAll;
begin
  AssertTrue(FWhy, Edited(MKV([Info, Tracks(Sub('fre',
    Num(ID_FLAGFORCED, 1)))], [], 100), 'New.mkv', ''));
  AssertEquals(0, Pos(Num(ID_FLAGFORCED, 1), Part(ID_TRACKS, FFile)));
  AssertTrue(Pos(Num(ID_FLAGDEFAULT, 0), Part(ID_TRACKS, FFile)) > 0);
end;

procedure TMKVWriterTests.TagsAtTheEnd;
var
  sFile, sOther: String;
begin
  sOther := Tag('', 'COMMENT', 'kept');
  // With room after them they stay; without, they go to the end.
  sFile := MKV([Info, Tracks('')], [El(ID_TAGS, sOther), Room(200)], 100);
  AssertTrue(FWhy, Edited(sFile, 'New.mkv', 'GRP'));
  AssertEquals('stayed', Length(sFile), Length(FFile));
  AssertTrue('group', Pos('GRP', Part(ID_TAGS, FFile)) > 0);
  sFile := MKV([Info, Tracks('')], [El(ID_TAGS, sOther),
    El(ID_CHAPTERS, 'some chapters')], 100);
  AssertTrue(FWhy, Edited(sFile, 'New.mkv', 'GRP'));
  AssertTrue('longer', Length(FFile) > Length(sFile));
  AssertTrue('group', Pos('GRP', Part(ID_TAGS, FFile)) > 0);
  AssertTrue('others', Pos('kept', Part(ID_TAGS, FFile)) > 0);
  AssertEquals('chapters', 'some chapters', Part(ID_CHAPTERS, FFile));
  // The next rename fits in the room left there.
  sFile := FFile;
  AssertTrue(FWhy, Edited(sFile, 'Newer.mkv', 'LONGERGROUP'));
  AssertEquals('no longer still', Length(sFile), Length(FFile));
end;

procedure TMKVWriterTests.NoRoomAtTheFront;
var
  sLong: String;
begin
  // The tags go to the end, and that makes room for the title.
  AssertTrue(FWhy, Edited(MKV([Info, Tracks(''), El(ID_TAGS,
    Tag('', 'COMMENT', 'a comment of some length, to make room'))], []),
    'A new name.mkv', 'GRP'));
  AssertTrue(Pos('A new name', FFile) < Pos(VIDEO, FFile));
  AssertTrue(Pos('GRP', FFile) > Pos(VIDEO, FFile));
  // Info goes too, if it has to.
  sLong := StringOfChar('x', 200) + '.mkv';
  AssertTrue(FWhy, Edited(MKV([Info, Tracks('')], []), sLong, 'GRP'));
  AssertTrue('title', Pos(El(ID_TITLE, sLong), Part(ID_INFO, FFile)) > 0);
  AssertTrue('group', Pos('GRP', Part(ID_TAGS, FFile)) > 0);
  AssertTrue('at the end', Pos(sLong, FFile) > Pos(VIDEO, FFile));
end;

procedure TMKVWriterTests.EveryAmountOfRoom;
var
  i: Integer;
begin
  // One byte left over can't be a Void; 128 and 129 change its form.
  for i := 2 to 420 do
  begin
    AssertTrue(IntToStr(i) + ' ' + FWhy, Edited(MKV([Info, Tracks(Sub('eng'))],
      [], i), 'A new name.mkv', 'GRP'));
    AssertTrue(IntToStr(i), Pos('A new name.mkv', Part(ID_INFO, FFile)) > 0);
    AssertTrue(IntToStr(i), Pos('GRP', Part(ID_TAGS, FFile)) > 0);
  end;
  for i := 2 to 420 do
    AssertTrue(IntToStr(i) + ' ' + FWhy, Edited(MKV([Info, Tracks('')],
      [El(ID_TAGS, Tag('', 'A', 'b')), Room(i)], 100), 'New.mkv', 'GRP'));
end;

procedure TMKVWriterTests.ChecksumsAreRenewed;
var
  sInfo: String;
begin
  AssertEquals('the usual CRC-32, low byte first',
    #$BF#$84#$26#$39#$F4#$CB'123456789', S(WithCRC32(B('123456789'))));
  sInfo := El(ID_INFO, S(WithCRC32(B(El(ID_TITLE, 'Old')))));
  AssertTrue(FWhy, Edited(MKV([sInfo, Tracks('')], [], 100), 'New.mkv', ''));
  AssertEquals(S(WithCRC32(B(El(ID_TITLE, 'New.mkv')))),
    Part(ID_INFO, FFile));
end;

procedure TMKVWriterTests.NoSeekHead;
begin
  // Not needed while everything stays at the front.
  AssertTrue(FWhy, Edited(Segment(Info + Tracks('') + Room(200) +
    El(ID_CLUSTER, VIDEO)), 'New.mkv', 'GRP'));
  CheckLeftAlone('no room', Segment(Info + Tracks('') +
    El(ID_CLUSTER, VIDEO)), 'no room, and no SeekHead');
end;

procedure TMKVWriterTests.LeftAlone;
var
  sFile: String;
begin
  sFile := MKV([Info, Tracks('')], [El(ID_CHAPTERS, 'x')], 200);
  CheckLeftAlone('empty', '', 'not Matroska');
  CheckLeftAlone('text', 'just some text', 'not Matroska');
  CheckLeftAlone('half', Copy(sFile, 1, Length(sFile) - 1), 'incomplete');
  CheckLeftAlone('more', sFile + 'x', 'something after its end');
  CheckLeftAlone('no Info', MKV([Tracks('')], [], 200), 'no Info');
  CheckLeftAlone('no Tracks', MKV([Info], [], 200),
    'Tracks isn''t at the front');
  CheckLeftAlone('two Infos', MKV([Info, Info, Tracks('')], [], 200),
    'two of a part there should be one of');
  CheckLeftAlone('checksum', Segment(El(ID_CRC32, '1234') + Info +
    Tracks('') + El(ID_CLUSTER, VIDEO)), 'a checksum of the whole file');
  CheckLeftAlone('wrong SeekHead', Segment(El(ID_SEEKHEAD, El(ID_SEEK,
    Num(ID_SEEKID, ID_TRACKS, 4) + Num(ID_SEEKPOSITION, 5))) + Info +
    Tracks('') + Room(200) + El(ID_CLUSTER, VIDEO)),
    'a part the SeekHead has wrong');
end;

procedure TMKVWriterTests.FailedWriteIsPutBack;
var
  bDone: Boolean;
  i, iFailed: Integer;
  sFile, sNow: String;
  Stream: TFailingStream;
begin
  // Every write there is, failing in turn. The tags move to the end here,
  // so there are several.
  sFile := MKV([Info, Tracks(Sub('eng'))], [El(ID_TAGS, Tag('', 'A', 'b')),
    El(ID_CHAPTERS, 'x')], 100);
  iFailed := 0;
  i := 0;
  repeat
    Inc(i);
    Stream := TFailingStream.Create;
    try
      Stream.WriteBuffer(sFile[1], Length(sFile));
      Stream.WritesLeft := i;
      bDone := EditMKVStream(Stream, 'New.mkv', 'GRP', FWhy);
      sNow := '';
      SetLength(sNow, Stream.Size);
      Move(Stream.Memory^, sNow[1], Stream.Size);
      if not bDone then
      begin
        Inc(iFailed);
        AssertTrue('put back after write ' + IntToStr(i), sNow = sFile);
        AssertTrue('says why', FWhy <> '');
      end;
    finally
      Stream.Free;
    end;
  until bDone or (i > 50);
  AssertTrue('done in the end', bDone);
  AssertEquals('new tags, length, front block, old tags', 4, iFailed);
end;

procedure TMKVWriterTests.Damaged;
var
  c: Char;
  i: Integer;
  sBad, sFile: String;
  Stream: TStringStream;
begin
  // Any byte wrong: changed soundly, or left exactly as it was. Nothing
  // may be raised.
  sFile := MKV([Info, Tracks(Sub('eng'))], [El(ID_TAGS, Tag('', 'A', 'b'))],
    60);
  for i := 1 to Length(sFile) do
    for c in [#0, #1, #$7F, #$80, #$FF] do
    begin
      sBad := sFile;
      sBad[i] := c;
      Stream := TStringStream.Create(sBad);
      try
        if not EditMKVStream(Stream, 'New.mkv', 'GRP', FWhy) then
          AssertTrue('as it was', Stream.DataString = sBad);
      finally
        Stream.Free;
      end;
    end;
end;

procedure TMKVWriterTests.ARealFile;
var
  F: TFileStream;
  sFile, sName, sProbe: String;
begin
  sName := GetTempFileName(GetTempDir(False), 'fmk');
  sFile := MKV([Info, Tracks(Sub('fre') + Sub('eng'))], [], 50);
  F := TFileStream.Create(sName, fmCreate);
  try
    F.WriteBuffer(sFile[1], Length(sFile));
  finally
    F.Free;
  end;
  try
    AssertTrue(FWhy, EditMKV(sName, 'Ünïcode.mkv', 'GRP', FWhy));
    AssertTrue(ProbeMKV(sName, sProbe));
    AssertEquals('2:2', SubTracksFromProbe(sProbe));
    F := TFileStream.Create(sName, fmOpenRead);
    try
      SetLength(sFile, F.Size);
      F.ReadBuffer(sFile[1], F.Size);
    finally
      F.Free;
    end;
    AssertTrue(Pos('Ünïcode.mkv', Part(ID_INFO, sFile)) > 0);
  finally
    DeleteFile(sName);
  end;
end;

procedure TMKVWriterTests.MissingFile;
begin
  AssertFalse(EditMKV('/no/such/file.mkv', 'x', 'y', FWhy));
  AssertTrue(FWhy <> '');
end;

initialization
  RegisterTest(TMKVWriterTests);
end.
