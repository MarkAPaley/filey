{ Filey - zipsources.inc

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   zipsources.inc

   What filey-src.zip holds, besides SHOWS.DBF and languages/*.po and
   *.pot: cSourceFiles from src, cResourceFiles from src/resources, each
   stored in the zip without its folder. Two readers, so one list:
   - uSourceZip (Tools > ZIP Source Code) includes it in its interface
     const section;
   - bundleme.sh takes every quoted name from it to make the zip itself.
   Keep each name in single quotes, and each list ending with ");".
============================================================================== }

  cSourceFiles: array[0..80] of String = (
    'uMain.pas', 'uMain.lfm', 'uBaseUtils.pas', 'uManagedUtils.pas',
    'uSmart.pas', 'uUtils.pas',
    'uDBF.pas', 'uDBFManager.pas', 'uDesktopIntegration.pas',
    'uEpGuideScraping.pas',
    'uEpisodeImport.pas', 'uEpisodeMatching.pas', 'uEpsPrefetch.pas',
    'uBrowser.pas', 'uBrowserTab.pas',
    'uReadmeTab.pas', 'uResourceExtractor.pas', 'uSourceCodeTab.pas',
    'uMyShows.pas', 'uSeasonDates.pas', 'uTVmaze.pas',
    'uShowsImport.pas', 'uSourceZip.pas', 'uVideoProbe.pas',
    'uNewName.pas', 'uRunEx.pas', 'uShowsFilter.pas', 'uTableFields.pas',
    'uUndoLogGrid.pas', 'uZipExtract.pas',
    'uReleaseGroup.pas', 'uOSDetector.pas', 'uTerminal.pas', 'uCmdLine.pas',
    'uStrings.pas', 'uLanguage.pas', 'uHTTPTrust.pas',
    'uToolDiscovery.pas', 'uRenameEngine.pas', 'uMKVBatch.pas', 'uMKVEdit.pas',
    'uMKVReader.pas', 'uMKVWriter.pas', 'uMatroska.pas',
    'uMP4Reader.pas',
    'uAboutReport.pas', 'uWineFonts.pas',
    'filey.lpi', 'zipsources.inc',
    'filey.lpr', 'filey64.png', 'license.txt', 'Privacy_Policy.html',
    // Its translations (LoadBundledDoc shows the one for the language).
    'Privacy_Policy.de.html', 'Privacy_Policy.es.html',
    'Privacy_Policy.fr.html', 'Privacy_Policy.he.html',
    'Privacy_Policy.it.html', 'Privacy_Policy.ja.html',
    'Privacy_Policy.ko.html', 'Privacy_Policy.nl.html',
    'Privacy_Policy.pl.html', 'Privacy_Policy.pt_BR.html',
    'Privacy_Policy.ru.html', 'Privacy_Policy.zh_CN.html',
    'README.html', 'README.md', 'README2.html', 'README2.md',
    // README.html's translations, shown the same way.
    'README.de.html', 'README.es.html', 'README.fr.html', 'README.he.html',
    'README.it.html', 'README.ja.html', 'README.ko.html', 'README.nl.html',
    'README.pl.html', 'README.pt_BR.html', 'README.ru.html',
    'README.zh_CN.html');
  // OpenSSL 3.5.10 for Windows: the *-x64 DLLs for win64 builds, the others
  // for win32 (see uUtils.CRYPTO_DLL_NAME). cacert.pem: Mozilla's trusted
  // root certificates, for checking HTTPS certificates (uHTTPTrust).
  cResourceFiles: array[0..7] of String = (
    'cacert.pem', 'ffprobe.exe', 'libcrypto-3.dll', 'libcrypto-3-x64.dll',
    'libssl-3.dll', 'libssl-3-x64.dll', 'mkvmerge.exe', 'mkvpropedit.exe');
