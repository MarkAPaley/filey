{ Filey - tcSourceCodeTab.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcSourceCodeTab;

{ The order of About > Source Code's tabs (uSourceCodeTab.SourceTabRank,
  SortSourceFileNames). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uSourceCodeTab;

type
  TSourceCodeTabTests = class(TTestCase)
  published
    procedure MainUnitFirstThenItsForm;
    procedure ProjectFilesLast;
    procedure RankIgnoresCaseAndFolder;
    procedure SortedByRankThenName;
  end;

implementation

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

initialization
  RegisterTest(TSourceCodeTabTests);
end.
