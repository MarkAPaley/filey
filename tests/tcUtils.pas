{ Filey - tcUtils.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcUtils;

{ Renaming safety (RenameWouldReplace) and running tools with arguments
  kept apart (RunExCommand), from uUtils. }

{$mode objfpc}{$H+}

interface

uses
  {$IFDEF UNIX}BaseUnix,{$ENDIF}
  Buttons, Classes, Controls, DB, Dialogs, FileUtil, Forms, Math, SysUtils, fpcunit,
  testregistry, uUtils, uRunEx;

type
  TRenameWouldReplaceTests = class(TTestCase)
  private
    FDir: String;
    function MakeFile(const AName: String): String;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ExistingTargetIsReplaced;
    procedure FreeTargetIsNot;
    procedure SameFileIsNot;
    procedure FolderTargetIsReplaced;
    {$IFDEF UNIX}
    procedure BrokenLinkTargetIsReplaced;
    {$ENDIF}
  end;

  // FindVideoFor: the video a sidecar (subtitles, .nfo) is named after.
  TFindVideoForTests = class(TTestCase)
  private
    function Find(const AVideos: array of String;
      const AFile: String): Integer;
  published
    procedure ByNameWhateverTheOrder;
    procedure KeepsLanguage;
    procedure LanguageSuffix;
    procedure LongestNameWins;
    procedure SubsFolder;
    procedure OtherFoldersDoNotMatch;
  end;

  // ExpandDroppedPath: a folder dropped on the list becomes its files.
  TExpandDroppedPathTests = class(TTestCase)
  private
    FDir: String;
    FExts, FList: TStringList;
    procedure MakeFile(const AName: String);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure FileStaysItself;
    procedure FolderBecomesItsFiles;
    procedure EmptyFolderAddsNothing;
    procedure OtherExtensionsAreSkipped;
    procedure OtherFileByItselfIsKept;
    {$IFDEF UNIX}
    procedure HiddenIsSkipped;
    procedure LinkedFolderIsNotFollowed;
    procedure LinkedFileIsListed;
    procedure DroppedLinkToFolderIsRead;
    {$ENDIF}
  end;

  TRunExCommandTests = class(TTestCase)
  published
    procedure WinePrefixGoesFirst;
    procedure BlankWinePrefixIsIgnored;
    procedure CommandTextQuotesEachArgument;
    {$IFDEF UNIX}
    procedure AwkwardFileNameArrivesUnchanged;
    {$ENDIF}
  end;

  // VideoResolutionLabel: the "1080" of a renamed file's "1080p".
  TVideoResolutionTests = class(TTestCase)
  published
    procedure StandardSizes;
    procedure WideShowsByWidth;
    procedure AnamorphicByHeight;
    procedure PaddedHeightSnaps;
    procedure SmallerThanHDKeepsHeight;
    procedure Unknown;
  end;

  // IsProgrammingError: which exceptions a "log it and carry on" handler
  // passes on instead.
  TProgrammingErrorTests = class(TTestCase)
  published
    procedure BugsAndExhaustion;
    procedure ExpectedFailures;
    procedure RealAccessViolation;
  end;

  // A dialog button given a longer caption than its standard one.
  // SplitNotes: the user's own {notes} in a file name.
  TSplitNotesTests = class(TTestCase)
  private
    procedure Check(const AName, AWithout, ANotes: String);
  published
    procedure NoteIsTakenOut;
    procedure SeveralNotes;
    procedure NotANote;
  end;

  TDialogButtonTests = class(TTestCase)
  published
    procedure LongCaptionFits;
  end;

implementation

procedure TSplitNotesTests.Check(const AName, AWithout, ANotes: String);
var
  sNotes, sWithout: String;
begin
  SplitNotes(AName, sWithout, sNotes);
  AssertEquals(AName, AWithout, sWithout);
  AssertEquals(AName, ANotes, sNotes);
end;

procedure TSplitNotesTests.NoteIsTakenOut;
begin
  Check('Show S59E12 {Tony gets shot}.mkv', 'Show S59E12.mkv',
    '{Tony gets shot}');
  Check('Show.S59E12.{Tony}.720p.mkv', 'Show.S59E12.720p.mkv', '{Tony}');
  Check('Show S59E12 {Tony} Pilot.mkv', 'Show S59E12 Pilot.mkv', '{Tony}');
  Check('Show S59E12{Tony}Pilot.mkv', 'Show S59E12 Pilot.mkv', '{Tony}');
  Check('{Tony} Show S59E12.mkv', 'Show S59E12.mkv', '{Tony}');
  Check('Show S59E12 {Mr. Élan}-GRP.mkv', 'Show S59E12-GRP.mkv',
    '{Mr. Élan}');
end;

procedure TSplitNotesTests.SeveralNotes;
begin
  Check('Show {a} S59E12 {b}.mkv', 'Show S59E12.mkv', '{a} {b}');
  Check('Show {a {b} c}.mkv', 'Show.mkv', '{a {b} c}');
end;

procedure TSplitNotesTests.NotANote;
begin
  Check('', '', '');
  Check('Show S59E12.mkv', 'Show S59E12.mkv', '');
  Check('Show {Tony.mkv', 'Show {Tony.mkv', '');
  Check('Show Tony}.mkv', 'Show Tony}.mkv', '');
  Check('Show { }.mkv', 'Show.mkv', '');
  // The whole name.
  Check('{Tony}.mkv', '{Tony}.mkv', '');
  Check('{Tony} {Ava}.mkv', '{Tony} {Ava}.mkv', '');
end;

procedure TDialogButtonTests.LongCaptionFits;
var
  Btn: TBitBtn;
  Dlg: TForm;
  i, iFound, iRight, iWidth, iHeight: Integer;
  OldMask: TFPUExceptionMask;
begin
  // GTK's own arithmetic trips FPC's floating-point checks. The LCL turns
  // them off in Application.Initialize, which this console program never
  // calls.
  OldMask := SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide,
    exOverflow, exUnderflow, exPrecision]);
  // A short message, so that it's the buttons that need the width.
  Dlg := CreateMessageDialog('?', mtConfirmation,
    [mbYes, mbNo, mbAll, mbCancel]);
  try
    SetDialogButtonCaption(Dlg, mrAll, '&All 1234567 of these many files');
    iFound := 0;
    iRight := 0;
    for i := 0 to Dlg.ComponentCount - 1 do
      if Dlg.Components[i] is TBitBtn then
      begin
        Btn := TBitBtn(Dlg.Components[i]);
        AssertTrue(Btn.Caption + ' overlaps', Btn.Left > iRight);
        iRight := Btn.Left + Btn.Width;
        if Btn.ModalResult <> mrAll then Continue;
        Inc(iFound);
        AssertEquals('&All 1234567 of these many files', Btn.Caption);
        iWidth := 0;
        iHeight := 0;
        Btn.GetPreferredSize(iWidth, iHeight, True);
        AssertTrue('caption cut off', Btn.Width >= iWidth);
      end;
    AssertEquals('one All button', 1, iFound);
    AssertTrue('inside the dialog', iRight < Dlg.ClientWidth);
  finally
    Dlg.Free;
    SetExceptionMask(OldMask);
  end;
end;

function TRenameWouldReplaceTests.MakeFile(const AName: String): String;
var
  SL: TStringList;
begin
  Result := IncludeTrailingPathDelimiter(FDir) + AName;
  SL := TStringList.Create;
  try
    SL.Add('x');
    SL.SaveToFile(Result);
  finally
    SL.Free;
  end;
end;

procedure TRenameWouldReplaceTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-' + IntToStr(GetProcessID) + '-' + IntToStr(GetTickCount64);
  ForceDirectories(FDir);
end;

procedure TRenameWouldReplaceTests.TearDown;
var
  SR: TSearchRec;
begin
  if FindFirst(IncludeTrailingPathDelimiter(FDir) + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then
        RemoveDir(IncludeTrailingPathDelimiter(FDir) + SR.Name)
      else
        DeleteFile(IncludeTrailingPathDelimiter(FDir) + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
  RemoveDir(FDir);
end;

procedure TRenameWouldReplaceTests.ExistingTargetIsReplaced;
begin
  AssertTrue(RenameWouldReplace(MakeFile('a.mkv'), MakeFile('b.mkv')));
end;

procedure TRenameWouldReplaceTests.FreeTargetIsNot;
begin
  AssertFalse(RenameWouldReplace(MakeFile('a.mkv'),
    IncludeTrailingPathDelimiter(FDir) + 'c.mkv'));
end;

procedure TRenameWouldReplaceTests.SameFileIsNot;
var
  s: String;
begin
  s := MakeFile('a.mkv');
  AssertFalse(RenameWouldReplace(s, s));
end;

procedure TRenameWouldReplaceTests.FolderTargetIsReplaced;
begin
  ForceDirectories(IncludeTrailingPathDelimiter(FDir) + 'sub');
  AssertTrue(RenameWouldReplace(MakeFile('a.mkv'),
    IncludeTrailingPathDelimiter(FDir) + 'sub'));
end;

{$IFDEF UNIX}
procedure TRenameWouldReplaceTests.BrokenLinkTargetIsReplaced;
var
  sLink: String;
begin
  sLink := IncludeTrailingPathDelimiter(FDir) + 'dangling.mkv';
  AssertEquals('symlink made', 0, FpSymlink(
    PChar(IncludeTrailingPathDelimiter(FDir) + 'nowhere'), PChar(sLink)));
  AssertTrue(RenameWouldReplace(MakeFile('a.mkv'), sLink));
end;
{$ENDIF}

procedure TRunExCommandTests.WinePrefixGoesFirst;
var
  C: TRunExCommand;
begin
  C := RunExCommand('wine ', 'C:\Program Files\ff.exe', ['-v']);
  AssertEquals('wine', C.Executable);
  AssertEquals(2, Length(C.Params));
  AssertEquals('C:\Program Files\ff.exe', C.Params[0]);
  AssertEquals('-v', C.Params[1]);
end;

procedure TRunExCommandTests.BlankWinePrefixIsIgnored;
var
  C: TRunExCommand;
begin
  C := RunExCommand('  ', '/usr/bin/ffprobe', ['-v', 'quiet']);
  AssertEquals('/usr/bin/ffprobe', C.Executable);
  AssertEquals(2, Length(C.Params));
end;

procedure TRunExCommandTests.CommandTextQuotesEachArgument;
begin
  AssertEquals('"wine" "C:\Program Files\ff.exe" "-v"',
    RunExCommandText(RunExCommand('wine', 'C:\Program Files\ff.exe', ['-v'])));
end;

{$IFDEF UNIX}
procedure TRunExCommandTests.AwkwardFileNameArrivesUnchanged;
const
  // Quotes, a space, and something a shell would expand.
  AWKWARD = 'My "Show" S01E01 $HOME.mkv';
var
  iExit: Integer;
begin
  AssertEquals(AWKWARD,
    RunEx(RunExCommand('', '/bin/echo', ['-n', AWKWARD]), iExit));
  AssertEquals('exit code', 0, iExit);
end;
{$ENDIF}


procedure TVideoResolutionTests.StandardSizes;
begin
  AssertEquals('2160', VideoResolutionLabel('3840', '2160'));
  AssertEquals('1440', VideoResolutionLabel('2560', '1440'));
  AssertEquals('1080', VideoResolutionLabel('1920', '1080'));
  AssertEquals('720', VideoResolutionLabel('1280', '720'));
end;

procedure TVideoResolutionTests.WideShowsByWidth;
begin
  AssertEquals('2:1 show', '1080', VideoResolutionLabel('1920', '960'));
  AssertEquals('2.39:1 film', '1080', VideoResolutionLabel('1920', '800'));
  AssertEquals('cropped a little', '1080', VideoResolutionLabel('1916', '1036'));
  AssertEquals('2.39:1 at 720p', '720', VideoResolutionLabel('1280', '536'));
  AssertEquals('scope UHD', '2160', VideoResolutionLabel('3840', '1600'));
end;

procedure TVideoResolutionTests.AnamorphicByHeight;
begin
  AssertEquals('HDV', '1080', VideoResolutionLabel('1440', '1080'));
  AssertEquals('4:3 at 960', '960', VideoResolutionLabel('1280', '960'));
end;

procedure TVideoResolutionTests.PaddedHeightSnaps;
begin
  AssertEquals('1080', VideoResolutionLabel('1920', '1088'));
  AssertEquals('1080', VideoResolutionLabel('1440', '1088'));
  AssertEquals('576', VideoResolutionLabel('720', '576'));
  AssertEquals('not within 2%', '1104', VideoResolutionLabel('1000', '1104'));
end;

procedure TVideoResolutionTests.SmallerThanHDKeepsHeight;
begin
  AssertEquals('480', VideoResolutionLabel('720', '480'));
  AssertEquals('PAL widescreen DVD', '576', VideoResolutionLabel('1024', '576'));
  AssertEquals('360', VideoResolutionLabel('640', '360'));
end;

procedure TVideoResolutionTests.Unknown;
begin
  AssertEquals('no width', '1080', VideoResolutionLabel('', '1080'));
  AssertEquals('no width, odd height', '960', VideoResolutionLabel('N/A', '960'));
  AssertEquals('nothing', '', VideoResolutionLabel('', ''));
  AssertEquals('width only', '1080', VideoResolutionLabel('1920', ''));
end;


procedure TProgrammingErrorTests.BugsAndExhaustion;
var
  E: Exception;
  C: ExceptClass;
begin
  for C in [EAccessViolation, EInvalidPointer, EStackOverflow,
    EAbstractError, EAssertionFailed, EInvalidCast, ERangeError, EIntOverflow,
    EDivByZero, EZeroDivide] do
  begin
    E := C.Create('x');
    try
      AssertTrue(C.ClassName, IsProgrammingError(E));
    finally
      E.Free;
    end;
  end;
end;

procedure TProgrammingErrorTests.ExpectedFailures;
var
  E: Exception;
  C: ExceptClass;
begin
  // What files, settings, tables and connections raise in normal use.
  for C in [Exception, EInOutError, EFOpenError, EFCreateError, EStreamError,
    EConvertError, EDatabaseError, EOSError] do
  begin
    E := C.Create('x');
    try
      AssertFalse(C.ClassName, IsProgrammingError(E));
    finally
      E.Free;
    end;
  end;
end;

procedure TProgrammingErrorTests.RealAccessViolation;
var
  P: PInteger;
  bCaught: Boolean = False;
begin
  P := nil;
  try
    P^ := 1;
  except
    on E: Exception do bCaught := IsProgrammingError(E);
  end;
  AssertTrue('a nil dereference counts', bCaught);
end;

// Paths are written with '/' here and changed to the platform's own.
function TFindVideoForTests.Find(const AVideos: array of String;
  const AFile: String): Integer;
var
  s: String;
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    for s in AVideos do SL.Add(SetDirSeparators(s));
    Result := FindVideoFor(SL, SetDirSeparators(AFile));
  finally
    SL.Free;
  end;
end;

procedure TFindVideoForTests.ByNameWhateverTheOrder;
begin
  AssertEquals(0, Find(['/tv/ep1', '/tv/ep2'], '/tv/ep1'));
  AssertEquals(1, Find(['/tv/ep1', '/tv/ep2'], '/tv/ep2'));
  AssertEquals(-1, Find(['/tv/ep1', '/tv/ep2'], '/tv/tvshow'));
  AssertEquals(-1, Find([], '/tv/ep1'));
end;

procedure TFindVideoForTests.LanguageSuffix;
begin
  AssertEquals(0, Find(['/tv/ep1', '/tv/ep2'], '/tv/ep1.en'));
  AssertEquals('ep10 is not ep1', -1, Find(['/tv/ep1'], '/tv/ep10'));
  AssertEquals(0, Find(['/tv/ep1', '/tv/ep2'], '/tv/ep1-nl'));
  AssertEquals('not a language', -1, Find(['/tv/ep1'], '/tv/ep1-extra'));
end;

procedure TFindVideoForTests.KeepsLanguage;
begin
  AssertEquals('', SidecarTag('Ep1', 'Ep1'));
  AssertEquals('.nl', SidecarTag('Ep1 - 2019-01-07-nl', 'ep1 - 2019-01-07'));
  AssertEquals('.en', SidecarTag('Ep1.en', 'ep1'));
  AssertEquals('.eng', SidecarTag('Ep1_eng', 'ep1'));
  AssertEquals('.English', SidecarTag('Ep1.English', 'ep1'));
  AssertEquals('.pt-BR', SidecarTag('Ep1.pt-BR', 'ep1'));
  AssertEquals('.zh-Hans', SidecarTag('Ep1.zh-Hans', 'ep1'));
  AssertEquals('.en.forced', SidecarTag('Ep1.en.forced', 'ep1'));
  AssertEquals('.en.hi', SidecarTag('Ep1.en.hi', 'ep1'));
  AssertEquals('.forced', SidecarTag('Ep1.forced', 'ep1'));
  AssertEquals('a release group', '', SidecarTag('Ep1-ZdS', 'ep1'));
  AssertEquals('', SidecarTag('Ep1.720p', 'ep1'));
  AssertEquals('', SidecarTag('Ep1.720p.en', 'ep1'));
  AssertEquals('', SidecarTag('Ep1.', 'ep1'));
  AssertEquals('', SidecarTag('Ep1en', 'ep1'));
  AssertEquals('another video', '', SidecarTag('Ep2.en', 'ep1'));
end;

procedure TFindVideoForTests.LongestNameWins;
begin
  AssertEquals(1, Find(['/tv/show', '/tv/show.s01e01'],
    '/tv/show.s01e01.en'));
end;

procedure TFindVideoForTests.SubsFolder;
begin
  AssertEquals(0, Find(['/tv/ep1', '/tv/ep2'], '/tv/subs/ep1'));
  AssertEquals('nearest', 1, Find(['/tv/ep1', '/tv/s2/ep1'],
    '/tv/s2/subs/ep1'));
end;

procedure TFindVideoForTests.OtherFoldersDoNotMatch;
begin
  AssertEquals(1, Find(['/tv/s1/ep1', '/tv/s2/ep1'], '/tv/s2/ep1'));
  AssertEquals(-1, Find(['/tv/s1/ep1'], '/tv/s2/ep1'));
  AssertEquals(-1, Find(['/tv/s1/ep1'], '/tv/s10/ep1'));
end;

procedure TExpandDroppedPathTests.MakeFile(const AName: String);
begin
  ForceDirectories(ExtractFileDir(FDir + AName));
  with TStringList.Create do
  try
    SaveToFile(FDir + AName);
  finally
    Free;
  end;
end;

procedure TExpandDroppedPathTests.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-drop-' + IntToStr(GetProcessID) + '-' +
    IntToStr(GetTickCount64) + PathDelim;
  ForceDirectories(FDir);
  FList := TStringList.Create;
  FExts := TStringList.Create;
  FExts.Add('.MKV');
  FExts.Add('.SRT');
end;

procedure TExpandDroppedPathTests.TearDown;
begin
  FreeAndNil(FList);
  FreeAndNil(FExts);
  // Removes links themselves, not what they point to.
  DeleteDirectory(ExcludeTrailingPathDelimiter(FDir), False);
end;

procedure TExpandDroppedPathTests.FileStaysItself;
begin
  MakeFile('a.mkv');
  ExpandDroppedPath(FDir + 'a.mkv', FList, FExts);
  AssertEquals(1, FList.Count);
  AssertEquals(FDir + 'a.mkv', FList[0]);
end;

procedure TExpandDroppedPathTests.FolderBecomesItsFiles;
var
  sSub: String;
begin
  sSub := 'Season 1' + PathDelim;
  MakeFile(sSub + 'b.mkv');
  MakeFile(sSub + 'a.srt');
  MakeFile('c.mkv');
  // With and without the trailing delimiter: no doubled one in the paths.
  ExpandDroppedPath(FDir, FList, FExts);
  ExpandDroppedPath(ExcludeTrailingPathDelimiter(FDir), FList, FExts);
  AssertEquals(6, FList.Count);
  AssertTrue('c', FList.IndexOf(FDir + 'c.mkv') >= 0);
  AssertTrue('a before b', FList.IndexOf(FDir + sSub + 'b.mkv') =
    FList.IndexOf(FDir + sSub + 'a.srt') + 1);
  AssertEquals(FList[0], FList[3]);
end;

procedure TExpandDroppedPathTests.OtherExtensionsAreSkipped;
begin
  MakeFile('cover.jpg');
  MakeFile('README');
  MakeFile('RARBG.txt');
  MakeFile('a.mkv');
  MakeFile('b.Mkv');
  ExpandDroppedPath(FDir, FList, FExts);
  AssertEquals(2, FList.Count);
  AssertEquals(FDir + 'a.mkv', FList[0]);
  AssertEquals(FDir + 'b.Mkv', FList[1]);
end;

procedure TExpandDroppedPathTests.OtherFileByItselfIsKept;
begin
  MakeFile('cover.jpg');
  ExpandDroppedPath(FDir + 'cover.jpg', FList, FExts);
  AssertEquals(1, FList.Count);
end;

procedure TExpandDroppedPathTests.EmptyFolderAddsNothing;
begin
  ExpandDroppedPath(FDir, FList, FExts);
  AssertEquals(0, FList.Count);
end;

{$IFDEF UNIX}
procedure TExpandDroppedPathTests.HiddenIsSkipped;
begin
  MakeFile('.hidden.mkv');
  MakeFile('.Trash-1000/old.mkv');
  MakeFile('a.mkv');
  ExpandDroppedPath(FDir, FList, FExts);
  AssertEquals(1, FList.Count);
  AssertEquals(FDir + 'a.mkv', FList[0]);
end;

procedure TExpandDroppedPathTests.LinkedFolderIsNotFollowed;
begin
  MakeFile('a.mkv');
  AssertEquals(0, fpSymlink(PChar(FDir), PChar(FDir + 'loop')));
  ExpandDroppedPath(FDir, FList, FExts);
  AssertEquals(1, FList.Count);
end;

procedure TExpandDroppedPathTests.LinkedFileIsListed;
begin
  MakeFile('a.mkv');
  AssertEquals(0, fpSymlink(PChar(FDir + 'a.mkv'), PChar(FDir + 'b.mkv')));
  ExpandDroppedPath(FDir, FList, FExts);
  AssertEquals(2, FList.Count);
end;

procedure TExpandDroppedPathTests.DroppedLinkToFolderIsRead;
begin
  MakeFile('real/a.mkv');
  AssertEquals(0, fpSymlink(PChar(FDir + 'real'), PChar(FDir + 'link')));
  ExpandDroppedPath(FDir + 'link', FList, FExts);
  AssertEquals(1, FList.Count);
  AssertEquals(FDir + 'link/a.mkv', FList[0]);
end;
{$ENDIF}

initialization
  RegisterTest(TDialogButtonTests);
  RegisterTest(TRenameWouldReplaceTests);
  RegisterTest(TFindVideoForTests);
  RegisterTest(TSplitNotesTests);
  RegisterTest(TExpandDroppedPathTests);
  RegisterTest(TRunExCommandTests);
  RegisterTest(TVideoResolutionTests);
  RegisterTest(TProgrammingErrorTests);

end.
