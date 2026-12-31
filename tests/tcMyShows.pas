{ Filey - tcMyShows.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}


unit tcMyShows;

{ The user's own shows (uMyShows): myshows.txt as shows are added, changed
  and deleted, and putting them into a rebuilt SHOWS.DBF. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, memds, fpcunit, testregistry, uMyShows;

type
  TMyShowsTests = class(TTestCase)
  private
    FData: TMemDataset;
    FMyShows: TMyShows;
    FName: String;
    procedure AddShow(const ATitle, ADir: String);
    function Contents: String;
    function DirOf(const ATitle: String): String;
    procedure Write(const AText: String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure NoFileUntilAShowIsAdded;
    procedure CommasAndQuotesSurvive;
    procedure EditedShowKeepsItsLine;
    procedure RemovedWhateverTheCase;
    procedure OtherLinesAreLeftAlone;
    procedure MergeAddsWhatIsMissing;
    procedure EpguidesWins;
    procedure MergeTwiceAddsNothing;
    procedure EmptyShowsStaysEmpty;
    procedure HandTypedLines;
    procedure NotUTF8;
  end;

implementation

uses
  uShowsImport;

procedure TMyShowsTests.SetUp;
begin
  FName := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-myshows-' + IntToStr(GetProcessID) + '.txt';
  DeleteFile(FName);
  FMyShows := TMyShows.Create(FName);
  FData := TMemDataset.Create(nil);
  FData.FieldDefs.Add('TITLE', ftString, 100);
  FData.FieldDefs.Add('DIRECTORY', ftString, 100);
  FData.FieldDefs.Add('SEARCHTHIS', ftString, 254);
  FData.CreateTable;
  FData.Open;
end;

procedure TMyShowsTests.TearDown;
begin
  FData.Free;
  FMyShows.Free;
  DeleteFile(FName);
end;

procedure TMyShowsTests.AddShow(const ATitle, ADir: String);
begin
  FData.Append;
  FData.FieldByName('TITLE').AsString := ATitle;
  FData.FieldByName('DIRECTORY').AsString := ADir;
  FData.Post;
end;

function TMyShowsTests.Contents: String;
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.LoadFromFile(FName);
    L.Delete(0);
    L.LineBreak := '|';
    Result := L.Text;
  finally
    L.Free;
  end;
end;

// The DIRECTORY of the row with ATitle; '?' when there is none.
function TMyShowsTests.DirOf(const ATitle: String): String;
begin
  Result := '?';
  FData.First;
  while not FData.EOF do
  begin
    if FData.FieldByName('TITLE').AsString = ATitle then
      Exit(FData.FieldByName('DIRECTORY').AsString);
    FData.Next;
  end;
end;

procedure TMyShowsTests.Write(const AText: String);
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Text := AText;
    L.SaveToFile(FName);
  finally
    L.Free;
  end;
end;

procedure TMyShowsTests.NoFileUntilAShowIsAdded;
begin
  AssertFalse(FMyShows.Has('Days of Our Lives'));
  FMyShows.Remove('Days of Our Lives');
  FMyShows.Put('', '  ', 'NoTitle');
  AssertFalse('no file', FileExists(FName));
  FMyShows.Put('', 'Days of Our Lives', '');
  AssertTrue(FMyShows.Has('days of our lives'));
  AssertEquals('"Days of Our Lives","",,,,|', Contents);
end;

procedure TMyShowsTests.CommasAndQuotesSurvive;
begin
  FMyShows.Put('', 'Me, Myself & "I"', 'Dir');
  AssertTrue(FMyShows.Has('Me, Myself & "I"'));
  AddShow('Alpha', 'Alpha');
  AssertEquals(1, FMyShows.MergeInto(FData));
  AssertEquals('Dir', DirOf('Me, Myself & "I"'));
end;

procedure TMyShowsTests.EditedShowKeepsItsLine;
begin
  FMyShows.Put('', 'One', 'A');
  FMyShows.Put('', 'Two', 'B');
  FMyShows.Put('One', 'First', 'C');
  AssertEquals('"First","C",,,,|"Two","B",,,,|', Contents);
  // Added again: changed, not listed twice.
  FMyShows.Put('', 'TWO', 'D');
  AssertEquals('"First","C",,,,|"TWO","D",,,,|', Contents);
end;

procedure TMyShowsTests.RemovedWhateverTheCase;
begin
  FMyShows.Put('', 'Élite', 'A');
  FMyShows.Put('', 'Elite', 'B');
  FMyShows.Remove('ÉLITE');
  AssertEquals('"Elite","B",,,,|', Contents);
end;

procedure TMyShowsTests.OtherLinesAreLeftAlone;
begin
  Write('title,directory'#10'One,A,note,  spaced'#10#10'Two,B');
  FMyShows.Put('', 'Three', 'C');
  AssertEquals('One,A,note,  spaced||Two,B|"Three","C",,,,|', Contents);
end;

procedure TMyShowsTests.MergeAddsWhatIsMissing;
begin
  AddShow('Alpha', 'Alpha');
  FMyShows.Put('', 'Days of Our Lives', 'tvmaze:812');
  AssertEquals(1, FMyShows.MergeInto(FData));
  AssertEquals('tvmaze:812', DirOf('Days of Our Lives'));
  FData.Last;
  AssertEquals('search key', ShowsSearchKey('Days of Our Lives',
    'tvmaze:812'), FData.FieldByName('SEARCHTHIS').AsString);
end;

procedure TMyShowsTests.EpguidesWins;
begin
  AddShow('Days of Our Lives', 'FromEpguides');
  FMyShows.Put('', 'days of our lives', 'Mine');
  AssertEquals(0, FMyShows.MergeInto(FData));
  AssertEquals('FromEpguides', DirOf('Days of Our Lives'));
end;

procedure TMyShowsTests.MergeTwiceAddsNothing;
begin
  AddShow('Alpha', 'Alpha');
  FMyShows.Put('', 'Mine', 'M');
  AssertEquals(1, FMyShows.MergeInto(FData));
  AssertEquals(0, FMyShows.MergeInto(FData));
end;

procedure TMyShowsTests.EmptyShowsStaysEmpty;
begin
  // allshows.txt is only imported into an empty SHOWS.DBF.
  FMyShows.Put('', 'Mine', 'M');
  AssertEquals(0, FMyShows.MergeInto(FData));
  AssertTrue(FData.IsEmpty);
end;

procedure TMyShowsTests.HandTypedLines;
begin
  // No header, a byte order mark, a title alone, a blank line.
  Write(#$EF#$BB#$BF'Days of Our Lives'#10#10'Law &amp; Order Mine,Law');
  AddShow('Alpha', 'Alpha');
  AssertEquals(2, FMyShows.MergeInto(FData));
  AssertEquals('', DirOf('Days of Our Lives'));
  AssertEquals('Law', DirOf('Law & Order Mine'));
  AssertTrue(FMyShows.Has('Law & Order Mine'));
end;

procedure TMyShowsTests.NotUTF8;
begin
  Write('title,directory'#10'Caf'#$E9',Cafe');
  AddShow('Alpha', 'Alpha');
  AssertEquals(1, FMyShows.MergeInto(FData));
  AssertEquals('Cafe', DirOf('Café'));
end;

initialization
  RegisterTest(TMyShowsTests);
end.
