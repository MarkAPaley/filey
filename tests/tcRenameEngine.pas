{ Filey - tcRenameEngine.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcRenameEngine;

{ The rules of a rename run (uRenameEngine): which rows are renamed,
  skipped or stop the run, the Undo direction, and the rename of one file
  with its safety checks - on real files in a temporary folder. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, System.UITypes, fpcunit, testregistry, uRenameEngine;

type
  TRenameEngineTests = class(TTestCase)
  private
    FAnswers: array of TModalResult; // what the "user" answers, in order
    FAsked: Integer;                 // how many times they were asked
    FCounts: String;                 // the All count of each question
    FDir: String;
    function Answer(const {%H-}AFrom, {%H-}ATo: String;
      ACount: Integer): TModalResult;
    procedure SetAnswers(const AAnswers: array of TModalResult);
    function MakeFile(const AName: String): String;
    function Row(const AFrom, ATo: String): TRenameOperationState;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure UndoRowGoesTheOtherWay;
    procedure EmptyRowSkippedWithoutAsking;
    procedure YesRenames;
    procedure NoSkips;
    procedure AllStopsAsking;
    procedure AllCountsTheFilesLeft;
    procedure CancelStops;
    procedure ClosingTheQuestionStops;
    procedure RenamesAFile;
    procedure MissingSourceIsSkipped;
    procedure MissingFolderIsSkipped;
    procedure ExistingTargetIsNeverReplaced;
    procedure NothingToRename;
    procedure UsenetNumberNameIsEightDigits;
    procedure UsenetNfoGivesTheRealName;
    procedure UsenetNfoOfAnotherNumberGivesNothing;
  end;

implementation

function TRenameEngineTests.Answer(const AFrom, ATo: String;
  ACount: Integer): TModalResult;
begin
  if FAsked > High(FAnswers) then
    Fail('asked more often than expected');
  Result := FAnswers[FAsked];
  Inc(FAsked);
  FCounts := FCounts + IntToStr(ACount) + ' ';
end;

procedure TRenameEngineTests.SetAnswers(const AAnswers: array of TModalResult);
var
  i: Integer;
begin
  SetLength(FAnswers, Length(AAnswers));
  for i := 0 to High(AAnswers) do FAnswers[i] := AAnswers[i];
  FAsked := 0;
  FCounts := '';
end;

function TRenameEngineTests.MakeFile(const AName: String): String;
var
  SL: TStringList;
begin
  Result := IncludeTrailingPathDelimiter(FDir) + AName;
  SL := TStringList.Create;
  try
    SL.Add(AName); // each file's own contents, to tell them apart
    SL.SaveToFile(Result);
  finally
    SL.Free;
  end;
end;

// A LIST.DBF row renaming AFrom to ATo, both in FDir.
function TRenameEngineTests.Row(const AFrom, ATo: String): TRenameOperationState;
begin
  Result := Default(TRenameOperationState);
  LoadRenameRow(Result, AFrom, IncludeTrailingPathDelimiter(FDir), ATo,
    IncludeTrailingPathDelimiter(FDir), False);
end;

procedure TRenameEngineTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-rename-' + IntToStr(GetProcessID) + '-' +
    IntToStr(GetTickCount64);
  ForceDirectories(FDir);
  SetAnswers([]);
end;

procedure TRenameEngineTests.TearDown;
var
  SR: TSearchRec;
begin
  if FindFirst(IncludeTrailingPathDelimiter(FDir) + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Attr and faDirectory) = 0 then
        DeleteFile(IncludeTrailingPathDelimiter(FDir) + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  RemoveDir(FDir);
end;

procedure TRenameEngineTests.UndoRowGoesTheOtherWay;
var
  Op: TRenameOperationState;
begin
  Op := Default(TRenameOperationState);
  LoadRenameRow(Op, ' old.mkv ', '/a/', ' new.mkv ', '/b/', True);
  AssertEquals('from', 'new.mkv', Op.From);
  AssertEquals('to', 'old.mkv', Op.sTo);
  AssertEquals('from path', '/b/', Op.FromPath.Value);
  AssertEquals('to path', '/a/', Op.ToPath.Value);
end;

procedure TRenameEngineTests.EmptyRowSkippedWithoutAsking;
var
  Op: TRenameOperationState;
begin
  Op := Row('a.mkv', '');
  AssertTrue(DecideRenameRow(Op, @Answer) = rdSkip);
  AssertEquals('not asked', 0, FAsked);
  AssertEquals('counted', 1, Op.SkipCount);
end;

procedure TRenameEngineTests.YesRenames;
var
  Op: TRenameOperationState;
begin
  SetAnswers([mrYes]);
  Op := Row('a.mkv', 'b.mkv');
  AssertTrue(DecideRenameRow(Op, @Answer) = rdRename);
  AssertEquals('not counted yet', 0, Op.SkipCount);
end;

procedure TRenameEngineTests.NoSkips;
var
  Op: TRenameOperationState;
begin
  SetAnswers([mrNo]);
  Op := Row('a.mkv', 'b.mkv');
  AssertTrue(DecideRenameRow(Op, @Answer) = rdSkip);
  AssertEquals('counted', 1, Op.SkipCount);
  AssertFalse('run goes on', Op.IsCancel);
end;

procedure TRenameEngineTests.AllStopsAsking;
var
  i: Integer;
  Op: TRenameOperationState;
begin
  SetAnswers([mrAll]);
  Op := Row('a.mkv', 'b.mkv');
  for i := 1 to 5 do
    AssertTrue(DecideRenameRow(Op, @Answer) = rdRename);
  AssertEquals('asked once', 1, FAsked);
end;

// Yes and No both count down; a row that isn't asked about doesn't.
procedure TRenameEngineTests.AllCountsTheFilesLeft;
var
  Op: TRenameOperationState;
begin
  SetAnswers([mrYes, mrNo, mrAll]);
  Op := Row('a.mkv', 'b.mkv');
  Op.AskCount := 4;
  DecideRenameRow(Op, @Answer);
  DecideRenameRow(Op, @Answer);
  Op.sTo := '';
  AssertFalse(HasRenameNames(Op));
  DecideRenameRow(Op, @Answer);
  Op.sTo := 'b.mkv';
  AssertTrue(HasRenameNames(Op));
  DecideRenameRow(Op, @Answer);
  DecideRenameRow(Op, @Answer);
  AssertEquals('4 3 2 ', FCounts);
  AssertEquals('none left', 0, Op.AskCount);
end;

procedure TRenameEngineTests.CancelStops;
var
  Op: TRenameOperationState;
begin
  SetAnswers([mrCancel]);
  Op := Row('a.mkv', 'b.mkv');
  AssertTrue(DecideRenameRow(Op, @Answer) = rdStop);
  AssertTrue(Op.IsCancel);
end;

procedure TRenameEngineTests.ClosingTheQuestionStops;
var
  Op: TRenameOperationState;
begin
  SetAnswers([mrNone]);
  Op := Row('a.mkv', 'b.mkv');
  AssertTrue(DecideRenameRow(Op, @Answer) = rdStop);
  AssertTrue(Op.IsCancel);
end;

procedure TRenameEngineTests.RenamesAFile;
var
  iErr: Integer;
  Op: TRenameOperationState;
begin
  MakeFile('a.mkv');
  Op := Row('a.mkv', 'Show S01E01 Pilot.mkv');
  AssertTrue(RenameEpisodeFile(Op, iErr) = roRenamed);
  AssertTrue('new name there', FileExists(
    IncludeTrailingPathDelimiter(FDir) + 'Show S01E01 Pilot.mkv'));
  AssertFalse('old name gone', FileExists(
    IncludeTrailingPathDelimiter(FDir) + 'a.mkv'));
  AssertEquals('counted as renamed', 1, Op.CopiedCount);
  AssertEquals('no skips', 0, Op.SkipCount);
end;

procedure TRenameEngineTests.MissingSourceIsSkipped;
var
  iErr: Integer;
  Op: TRenameOperationState;
begin
  Op := Row('gone.mkv', 'b.mkv');
  AssertTrue(RenameEpisodeFile(Op, iErr) = roSourceMissing);
  AssertEquals(1, Op.SkipCount);
end;

procedure TRenameEngineTests.MissingFolderIsSkipped;
var
  iErr: Integer;
  Op: TRenameOperationState;
begin
  MakeFile('a.mkv');
  Op := Row('a.mkv', 'b.mkv');
  Op.ToPath := IncludeTrailingPathDelimiter(FDir) + 'no-such-folder/';
  AssertTrue(RenameEpisodeFile(Op, iErr) = roFolderMissing);
  AssertEquals(1, Op.SkipCount);
end;

procedure TRenameEngineTests.ExistingTargetIsNeverReplaced;
var
  iErr: Integer;
  Op: TRenameOperationState;
  SL: TStringList;
begin
  MakeFile('a.mkv');
  MakeFile('b.mkv');
  Op := Row('a.mkv', 'b.mkv');
  AssertTrue(RenameEpisodeFile(Op, iErr) = roTargetExists);
  AssertEquals('skipped', 1, Op.SkipCount);
  AssertTrue('a.mkv still there',
    FileExists(IncludeTrailingPathDelimiter(FDir) + 'a.mkv'));
  // b.mkv is still b.mkv, not a.mkv's contents.
  SL := TStringList.Create;
  try
    SL.LoadFromFile(IncludeTrailingPathDelimiter(FDir) + 'b.mkv');
    AssertEquals('b.mkv untouched', 'b.mkv', Trim(SL.Text));
  finally
    SL.Free;
  end;
end;

procedure TRenameEngineTests.NothingToRename;
var
  iErr: Integer;
  Op: TRenameOperationState;
begin
  Op := Default(TRenameOperationState);
  AssertTrue(RenameEpisodeFile(Op, iErr) = roNothingToRename);
  AssertEquals(1, Op.SkipCount);
end;

procedure TRenameEngineTests.UsenetNumberNameIsEightDigits;
begin
  AssertTrue(IsUsenetNumberName('20112410'));
  AssertFalse('seven digits', IsUsenetNumberName('2011241'));
  AssertFalse('nine digits', IsUsenetNumberName('201124101'));
  AssertFalse('a letter', IsUsenetNumberName('2011241a'));
  AssertFalse('the .nfo''s name',
    IsUsenetNumberName('20112410 The.Flash.2014.S08E01'));
end;

// The case in README2's "Renaming oddly-named UseNet files" screenshots,
// which stopped working when the 8-digit check was anchored with ^...$ and
// the same expression was then used to split the .nfo's name.
procedure TRenameEngineTests.UsenetNfoGivesTheRealName;
begin
  AssertEquals('The.Flash.2014.S08E01.Armageddon.Part.1.1080p',
    UsenetNfoTarget('20112410',
    '20112410 The.Flash.2014.S08E01.Armageddon.Part.1.1080p'));
  AssertEquals('nothing after the number', '',
    UsenetNfoTarget('20112410', '20112410'));
  AssertEquals('only spaces after it', '',
    UsenetNfoTarget('20112410', '20112410   '));
end;

procedure TRenameEngineTests.UsenetNfoOfAnotherNumberGivesNothing;
begin
  AssertEquals('', UsenetNfoTarget('20112410', '20112411 Other.Show.S01E01'));
  AssertEquals('number not at the start', '',
    UsenetNfoTarget('20112410', 'Show 20112410 S01E01'));
end;

initialization
  RegisterTest(TRenameEngineTests);

end.
