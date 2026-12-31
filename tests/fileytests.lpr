{ Filey - unit tests

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

{ ==============================================================================
   fileytests

   Console fpcunit tests for the parts of Filey that don't need the main
   window: episode-number parsing, release groups, the rules of a rename
   run, MKV edits, the About report, running and finding tools, HTTPS trust,
   the translations, the Readme tab's links and extracting the bundled
   files.

   Build and run, from src/tests:
     lazbuild fileytests.lpi
     bin/fileytests --all --format=plain
   It exits non-zero if any test fails. Run it from src/tests: the
   translation tests read ../languages. Like filey itself, it makes a
   config folder of its own (~/.config/fileytests on Linux), left empty.
  ============================================================================== }

program fileytests;

{$mode objfpc}{$H+}

uses
  // Threads on Unix, as in filey.lpr: running tools in parallel needs them.
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, // the LCL, which uUtils needs, wants a widgetset
  Classes, consoletestrunner, fpcunit,
  tcEpisodeImport, tcEpsPrefetch, tcWebAddress, tcEpisodeMatching, tcReleaseGroup, tcUtils, tcHTTPTrust,
  tcToolDiscovery,
  tcRenameEngine, tcMKVEdit, tcAboutReport, tcTranslations, tcReadmeLinks,
  tcResourceExtractor, tcMyShows, tcSeasonDates, tcTVmaze, tcShowsImport, tcSourceCodeTab, tcSourceZip,
  tcMKVBatch, tcNewName, tcShowsFilter, tcTableFields, tcUndoLogGrid,
  tcVideoProbe, tcMKVReader, tcMKVWriter, tcMP4Reader, tcGuards;

type
  TFileyTestRunner = class(TTestRunner)
  end;

var
  App: TFileyTestRunner;

begin
  DefaultRunAllTests := True;
  DefaultFormat := fPlain;
  App := TFileyTestRunner.Create(nil);
  try
    App.Initialize;
    App.Title := 'filey tests';
    App.Run;
  finally
    App.Free;
  end;
  // TTestRunner itself sets a non-zero exit code if any test failed.
end.
