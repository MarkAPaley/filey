{ Filey - tcSourceCodeTab.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcSourceCodeTab;

{ The order of About > Source Code's tabs (uSourceCodeTab.SourceTabRank,
  SortSourceFileNames), and who frees its tabs: the page control alone,
  whichever of it and TSourceViewManager goes first. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ComCtrls, fpcunit, testregistry, uManagedUtils,
  uSourceCodeTab;

type
  TSourceCodeTabTests = class(TTestCase)
  published
    procedure MainUnitFirstThenItsForm;
    procedure ProjectFilesLast;
    procedure RankIgnoresCaseAndFolder;
    procedure SortedByRankThenName;
  end;

  // Notified by each tab and its controls as they are freed: one freed twice
  // would crash or be counted twice, one never freed wouldn't be counted.
  TSourceViewTests = class(TTestCase)
  private
    FFreed: TFPList;
    FManager: TSourceViewManager;
    FPages: TPageControl;
    FWatcher: TComponent;
    procedure CheckAllFreedOnce;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ClearFreesEveryTab;
    procedure ClearTwiceThenAddAgain;
    procedure ManagerGoesFirst;
    procedure PageControlGoesFirst;
  end;

implementation

const
  VIEW_COUNT = 3;
  CONTROLS_PER_VIEW = 6; // the sheet and the five controls on it

type
  TFreeWatcher = class(TComponent)
  public
    Freed: TFPList;
  protected
    procedure Notification(AComponent: TComponent;
      Operation: TOperation); override;
  end;

procedure TFreeWatcher.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and Assigned(Freed) then Freed.Add(AComponent);
end;

procedure TSourceCodeTabTests.MainUnitFirstThenItsForm;
begin
  AssertEquals(0, SourceTabRank('uMain.pas'));
  AssertEquals(1, SourceTabRank('uMain.lfm'));
  AssertEquals(2, SourceTabRank('uUtils.pas'));
end;

procedure TSourceCodeTabTests.ProjectFilesLast;
begin
  AssertEquals(3, SourceTabRank('filey.lpi'));
  AssertEquals(3, SourceTabRank('filey.lpr'));
end;

procedure TSourceCodeTabTests.RankIgnoresCaseAndFolder;
begin
  AssertEquals(0, SourceTabRank('src/UMAIN.PAS'));
  AssertEquals(3, SourceTabRank('src/Filey.LPI'));
end;

procedure TSourceCodeTabTests.SortedByRankThenName;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.CommaText := 'filey.lpr,uUtils.pas,filey.lpi,uBrowserTab.pas,' +
      'uMain.lfm,uBrowser.pas,uMain.pas,uAboutReport.pas';
    SortSourceFileNames(SL);
    // uBrowser.pas before uBrowserTab.pas: by file name, not by the text
    // with its extension.
    AssertEquals('uMain.pas,uMain.lfm,uAboutReport.pas,uBrowser.pas,' +
      'uBrowserTab.pas,uUtils.pas,filey.lpi,filey.lpr', SL.CommaText);
  finally
    SL.Free;
  end;
end;

{ TSourceViewTests }

procedure TSourceViewTests.SetUp;
var
  i: Integer;
begin
  FFreed := TFPList.Create;
  FWatcher := TFreeWatcher.Create(nil);
  TFreeWatcher(FWatcher).Freed := FFreed;
  FPages := TPageControl.Create(nil);
  for i := 0 to VIEW_COUNT - 1 do
  begin
    FManager.AddSourceView(FPages, 'uUnit' + IntToStr(i) + '.pas', 'path');
    FManager.GetTabSheet(i).FreeNotification(FWatcher);
    FManager.GetBitBtnNext(i).FreeNotification(FWatcher);
    FManager.GetBitBtnPrev(i).FreeNotification(FWatcher);
    FManager.GetEditButton(i).FreeNotification(FWatcher);
    FManager.GetPanel(i).FreeNotification(FWatcher);
    FManager.GetSynEdit(i).FreeNotification(FWatcher);
    // As TSourceCodeTab does: a control's parent needn't be its owner.
    FManager.GetEditButton(i).Parent := FManager.GetPanel(i);
  end;
end;

procedure TSourceViewTests.TearDown;
begin
  FManager.Forget;
  FreeAndNil(FPages);
  FreeAndNil(FWatcher);
  FreeAndNil(FFreed);
end;

procedure TSourceViewTests.CheckAllFreedOnce;
begin
  AssertEquals(VIEW_COUNT * CONTROLS_PER_VIEW, FFreed.Count);
end;

procedure TSourceViewTests.ClearFreesEveryTab;
begin
  AssertEquals(VIEW_COUNT, FPages.PageCount);
  FManager.Clear;
  AssertEquals(0, FManager.GetCount);
  AssertEquals(0, FPages.PageCount);
  CheckAllFreedOnce;
end;

procedure TSourceViewTests.ClearTwiceThenAddAgain;
begin
  FManager.Clear;
  FManager.Clear;
  CheckAllFreedOnce;
  FManager.AddSourceView(FPages, 'uUnit0.pas', 'path');
  AssertEquals(1, FManager.GetCount);
  AssertEquals(1, FPages.PageCount);
end;

// The manager's own end frees nothing: the tabs stay until their page
// control goes.
procedure TSourceViewTests.ManagerGoesFirst;
begin
  Finalize(FManager);
  Initialize(FManager);
  AssertEquals(VIEW_COUNT, FPages.PageCount);
  AssertEquals(0, FFreed.Count);
  FreeAndNil(FPages);
  CheckAllFreedOnce;
end;

procedure TSourceViewTests.PageControlGoesFirst;
begin
  FreeAndNil(FPages);
  CheckAllFreedOnce;
  FManager.Forget; // as TSourceCodeTab.Notification does
  FManager.Clear;
  Finalize(FManager);
  Initialize(FManager);
  CheckAllFreedOnce;
end;

initialization
  RegisterTest(TSourceCodeTabTests);
  RegisterTest(TSourceViewTests);
end.
