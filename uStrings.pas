{ Filey - uStrings.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uStrings

   Every user-facing text the units show - dialogs, status-bar messages,
   hints, captions set in code, the About report's readable parts, the
   --help/--version output - as resourcestrings, so the compiler lists them
   in uStrings.rsj (in the unit output folder) for translation.

   Not here, on purpose: debug.log/error.log messages (DebugLog, LogError),
   INI keys, DBF field and table names, file names, URLs, command lines,
   regular expressions, dialog
   IDs (they name the "don't show again" INI entries), and the Wine
   launcher notes in uDesktopIntegration (they are log lines too).

   Texts with values in them are Format patterns: keep every %s/%d (and
   %0:s-style indexes) when translating, in the English order. Lazarus
   flags a translation that reorders them (%1:s ... %0:s) as "fuzzy,
   badformat", and such translations are not used: reword instead.

   Translations live in languages/filey.<lang>.po; Lazarus regenerates
   languages/filey.pot and merges new strings into them when the project
   is built in the IDE (lazbuild does not).

   rsInstallHintPrefix is also searched for (uOSDetector.
   ExtractInstallCommand), so its translation must not occur anywhere
   else in an About value.

   Grouped by the unit that uses them; a few (rsErrorPrefix, rsInformation,
   rsNoVersionFound, rsReady, ...) are shared.
============================================================================== }

unit uStrings;

{$mode objfpc}{$H+}

interface

resourcestring
  // --- uMain -----------------------------------------------------------------
  rsDeleteIniFileCaption =
    'Delete %s configuration file';
  rsDropFilesHint =
    'Drop here files to be renamed, or a folder containing them';
  rsNoFilesInFolder =
    'No video or subtitle files found in %s';
  rsCouldNotDelete =
    'Could not delete %s';
  rsChangeMainFonts =
    'Change Main Fonts';
  rsProcessingEpisodes =
    'Processing %d of %d episodes...';
  rsProcessedEpisodes =
    'Processed %d episodes successfully';
  rsMeasureFieldWidths =
    'Measure field widths';
  rsMinFieldWidths =
    'Minimum required field widths:';
  rsFieldWidthChars =
    '%4d chars';
  rsLongestFieldWidths =
    'Longest widths of fields:';
  rsEpisodesNotCopiedReadOnly =
    '%s Episodes not copied: %s is read-only because %s';
  rsOpenDialogRaised =
    'Could not show the Open dialog: %s';
  rsOpenDialogNotShown =
    'The Open dialog could not be shown. Drag and drop files onto the list instead.';
  rsOpenDialogFailed =
    'The Open dialog could not be shown (error $%.4x). Drag and drop files onto the list instead.';
  rsEpisodesNotUpdatedOffline =
    'EPISODES NOT UPDATED! -- NO INTERNET CONNECTION!';
  rsChangeEditorFont =
    'Change Editor Font';
  rsChangeStatusBarFont =
    'Change StatusBar Font';
  rsZapConfirm =
    'Zap?' + LineEnding +
    'Delete, Re-Download, and then re-create the Shows and Episodes databases?';
  rsZapCouldNotProceed =
    'Zap could not proceed:' + LineEnding + LineEnding + '%s';
  rsZipMissingFiles =
    'Nothing was zipped. These files are listed in actZipSourcesExecute, but are not in "%s":'
    + LineEnding + LineEnding + '%s';
  rsZipUnlistedFiles =
    'These files in "%s" are not in actZipSourcesExecute''s cSourceFiles, so the zip would leave them out:'
    + LineEnding + LineEnding + '%s' + LineEnding + LineEnding +
    'Zip anyway?';
  rsZipCancelled =
    'Zip Sources cancelled: no zip was made, the previous one is unchanged.';
  rsZipShowsNotRebuilt =
    'Nothing was zipped: SHOWS.DBF could not be rebuilt.' +
    LineEnding + LineEnding + '%s';
  rsZippingSourceFiles =
    'Zipping Source Files...';
  rsZipSnapshotFailed =
    'Could not snapshot "%sSHOWS.DBF" to "%s" for zipping.';
  rsErrorPrefix =
    'Error: %s';
  rsFilesZippedTo =
    '%s files zipped to: %s';
  rsZipDone =
    'Sources zipped. Rebuild filey to embed the new filey-src.zip.';
  rsZipFailed =
    'Zip Sources failed; filey-src.zip is unchanged (see the list for the error).';
  rsMoveAppImageTitle =
    'Keep filey somewhere it will stay?';
  rsMoveAppImageQuestion =
    'filey is running from' + LineEnding + '  %s' + LineEnding +
    LineEnding + 'Files there are often cleaned out. Move filey to' +
    LineEnding + '  %s' + LineEnding + LineEnding +
    'filey keeps running, and its desktop launcher and menu entry will start it from the new place.';
  rsMoveItButton =
    'Move it';
  rsNotNowButton =
    'Not now';
  rsDontAskAgainButton =
    'Don''t ask again';
  rsAppImageMoveFailed =
    'filey could not be moved to %s.' + LineEnding + LineEnding + '%s';
  rsAppImageMoved =
    'filey is now in' + LineEnding + '  %s' + LineEnding +
    LineEnding + 'Start it from there, from the application menu or from its desktop launcher from now on. This copy keeps running until you close it.';
  rsInstallMenuCopy =
    'Copy';
  rsInstallMenuTerminal =
    'Open in Terminal (press Enter there to run it)';
  rsInstallMenuCheck =
    'Check again for missing programs';
  rsToolsCheckedAgain =
    'Checked again';
  rsInstallFinished =
    'Install finished';
  rsTerminalClosed =
    'Terminal closed';
  rsInstallCancelled =
    'Install cancelled.';
  rsInstallExitCode =
    'The install command ended with exit code %d';
  rsTerminalOpenFailed =
    '%s could not open the command (exit code %d). It is on the clipboard: paste it into a terminal and press Enter.';
  rsStoppedWaitingTerminal =
    'Stopped waiting for the terminal';
  rsToolsAllFound =
    '%s. All external programs were found.';
  rsToolsSomeFound =
    '%s. Some were found; still missing: %s.';
  rsToolsStillMissing =
    '%s. Still not found: %s.';
  rsCommandOnClipboard =
    '%s The command is on the clipboard: paste it into a terminal (Ctrl+Shift+V) and press Enter.';
  rsTerminalOpened =
    'Opened %s: press Enter there to run "%s". filey looks for the programs again when it has finished.';
  rsClearFindHint =
    'Clear Find';
  rsFindTextHint =
    'Find Text';
  rsFindNextHint =
    'Find Next';
  rsFindPreviousHint =
    'Find Previous';
  rsSourceCodeHint =
    'Source Code';
  rsLoadingUrl =
    'Loading %s ...';
  rsCouldNotOpenUrl =
    'Could not open %s: %s';
  rsNotWebAddress =
    'Not a web address: "%s". Only http:// and https:// pages can be shown here.';
  rsOnlyEpGuidesPages =
    'The Browser tab shows only epguides.com pages, not %s. Links to other sites open in your web browser.';
  rsAboutNotFound =
    ' [NOT FOUND]';
  rsAboutInstallTip =
    'double-click to copy, right-click for more';
  rsAboutExists =
    ' [exists]';
  rsAboutNoPath =
    '[no path]';
  rsNoVersionFound =
    ' [No Version Found]';
  rsAboutViaWine =
    '%s (via Wine)';
  rsAboutBundledToolMissing =
    'The bundled copy could not be extracted or would not run';
  rsOpenSSLNotLoadedYet =
    'Not loaded yet (it loads on the first download)';
  rsOpenSSLLoadedNoVersion =
    'Loaded (version not reported)';
  rsOpenSSLNotLoaded =
    'NOT LOADED - downloads will fail';
  rsOpenSSLNotLoadedHint =
    'NOT LOADED - downloads will fail. %s';
  rsRecordsFiltered =
    '%d / %d filtered/records';
  rsRecordCountOne =
    '%d record';
  rsRecordCountMany =
    '%d records';
  rsRecordCountUnavailable =
    'record count unavailable';
  rsAboutTableNotOpen =
    '%s [NOT OPEN]';
  rsAboutInMemory =
    '(in memory)';
  rsAboutCountInMemory =
    '%s (in memory)';
  rsAboutReadOnly =
    ' [READ-ONLY]';
  rsAboutWorkingCopy =
    ' [WORKING COPY]';
  rsAboutWineLaunchers =
    'Wine launchers';
  rsAboutWineNotTried =
    'not tried yet this run';
  rsAboutZapAction =
    '"Zap Shows and Episodes, rebuild from new allshows.txt"';
  rsAboutNotNeeded =
    ' [not needed]';
  rsAllShowsNotNeeded =
    'SHOWS.DBF already has the shows list. It is downloaded again only by %s';
  rsAllShowsEmptyOnline =
    'SHOWS.DBF is empty. Restart filey, or use %s, to download it from epguides.com';
  rsAllShowsEmptyOffline =
    'SHOWS.DBF is empty and filey is offline. Connect to the internet, then restart filey to download it from epguides.com';
  rsAboutVersion =
    '%s (version: %s%s)';
  rsAboutWpoBuild =
    ' [WPO build]';
  rsAboutStorePackage =
    ' [Microsoft Store package]';
  rsAboutDebugBuild =
    ' [DEBUG build]';
  rsAboutFileName =
    'FileName:';
  rsAboutFileDescription =
    'File description:';
  rsAboutCompanyName =
    'CompanyName:';
  rsNo =
    'No';
  rsAboutInternetConnected =
    'Internet Connected';
  rsAboutPlatform =
    'Platform';
  rsAboutThemesEnabled =
    'Themes Enabled';
  rsAboutConfigFolder =
    'Configuration Folder';
  rsAboutIniFile =
    'INI File';
  rsAboutDataFolder =
    'Data Folder';
  rsAboutProgramFolder =
    'Program Folder';
  rsYes =
    'Yes';
  rsAboutTotalMemory =
    'Total Allocated Memory';
  rsKilobytes =
    '%d KB';
  rsCheckingTools =
    'Checking ffprobe, mkvmerge and mkvpropedit...';
  rsCannotZapReadOnly =
    'Cannot Zap %s: it is read-only because %s.';
  rsZapTableConfirm =
    'Are you CERTAIN that you want to Zap (completely delete) and refresh the %s database?';
  rsInstallMenuCopyCommand =
    'Copy:  %s';
  rsOpenItem =
    'Open %s';
  rsCheckingInternet =
    'Checking internet connection...';
  rsOpeningDatabases =
    'Opening databases...';
  rsDownloadingEpisodeNames =
    'Downloading Episode Names...';
  rsDownloadingShowsList =
    'Downloading shows list...';
  rsTypeWebAddressHint =
    'Type an epguides.com address, then press Enter or click Go!';
  rsShowingUrlHint =
    'Showing: %s';
  rsExtractionError =
    'Extraction Error';
  rsFailedToExtract =
    'Failed to extract %s';
  rsFinalizingIndexes =
    'Finalizing indexes...';
  rsSyncedRecords =
    'Synced %d records in %d seconds';
  rsSearchingTitleByEpisode =
    'Searching for Title by Episode Name...';
  rsNotWebPageOpenedOutside =
    'Not a web page, so it was opened outside %s: %s';
  rsNotWebPageNoProgram =
    'Not a web page, and no program is set up to open it: %s';
  rsReadingShowsList =
    'Reading shows list: %d%%';
  rsOpenedOutside =
    'Opened outside %s: %s';
  rsNoProgramToOpen =
    'No program is set up to open %s';
  rsLoadingImagesFor =
    'Loading images for %s';
  rsErrorLoadingResource =
    'Error loading resource: %s';
  rsRenamedNotLoggedReadOnly =
    '%s Renamed, but not logged for Undo: %s is read-only because %s';
  rsConfirmInsert =
    'Confirm Insert';
  rsEnvironmentVariables =
    'Environment Variables:';
  rsRenamedOneFile =
    'Renamed %s file.';
  rsRenamedFiles =
    'Renamed %s files.';
  rsFilesNotRenamed =
    'Files NOT renamed.';
  rsCanceled =
    'Canceled.';
  rsSkippedOneFile =
    'Skipped %s file.';
  rsSkippedFiles =
    'Skipped %s files.';
  rsReservedLookalikes =
    'look-alikes for : ? * / \ | < > "';
  rsReservedUnderscores =
    'underscores for : ? * / \ | < > "';
  rsSeparatorSpaces =
    'spaces';
  rsSeparatorDots =
    'dots';
  rsNewFileNamesStatus =
    'New file names: %s, words separated by %s. Names already in the list keep their style; Clear and add the files again to restyle them.';
  rsRenameFolderConfirm =
    'Rename this folder to match "%s"?' + LineEnding + LineEnding +
    'From:' + LineEnding + '%s' + LineEnding + 'To:' + LineEnding +
    '%s' + LineEnding + LineEnding +
    'This renames the folder on disk so future episodes inside it are found automatically, without asking again.' +
    LineEnding + LineEnding +
    'Only agree if every file in this folder belongs to "%s". Choose No if the folder mixes episodes from more than one show.';
  rsCouldNotRenameFolder =
    'Could not rename folder: %s';
  rsRenamedFolder =
    'Renamed folder to "%s" (%d pending item(s) updated).';
  rsProcessingFileOf =
    'Processing file %s of %s...';
  rsProcessingFiles =
    'Processing %s files...';
  rsProcessedFiles =
    'Processed %s files successfully';
  rsNotSavedReadOnly =
    '%s Not saved: %s is read-only because %s';
  rsNotSavedLocked =
    '%s Not saved: %s';
  rsCouldNotPost =
    'Error: could not post to %s - %s';
  rsReadingFileDetails =
    'Reading file details: %d of %d...';
  rsRenameConfirm =
    'Rename?' + LineEnding + LineEnding + 'From:' + LineEnding +
    '%s' + LineEnding + 'To:' + LineEnding + '%s';
  rsSourceFileMissing =
    'Error: Source file missing - %s';
  rsSourceFilesComboHint =
    'Choose a source file to show, or type part of its name to filter the list';
  rsDestinationInvalid =
    'Error: Destination path invalid - %s';
  rsRenameTargetExists =
    'Not renamed:' + LineEnding + '%s' + LineEnding + LineEnding +
    'This file is already there, and would have been replaced:' +
    LineEnding + '%s';
  rsSkippedTargetExists =
    'Skipped: %s already exists';
  rsAttemptRenameTo =
    'Attempt rename to: %s';
  rsRenameFailed =
    'Failed to rename.' + LineEnding + 'Reason: %s (Code %d)' +
    LineEnding + LineEnding + 'From: %s' + LineEnding + 'To: %s';
  rsSystemErrorCouldNotRename =
    'System Error: Could not rename %s';
  // The All button of rsRenameEpisodeConfirm; %d: how many files it renames.
  rsRenameAllButton =
    '&All %d';
  rsRenameEpisodeConfirm =
    'Rename this episode?' + LineEnding + LineEnding + 'From:' +
    LineEnding + '%s' + LineEnding + 'To:' + LineEnding + '%s';
  rsImportProgress =
    '%d/%d (%d sec)';
  rsBatchProgress =
    '%s (%d of %d) ...';
  rsNotSavedFieldReadOnly =
    '%s Not saved: %s.%s - %s';
  rsErrorUpdatingField =
    'Error updating %s.%s to "%s": %s';
  rsUnexpectedSafeSetDbField =
    'Unexpected error in SafeSetDbField: %s';
  rsSelectAShow =
    'Did not match Series Name' + LineEnding +
    'based upon Title or Episode Names.' + LineEnding + LineEnding +
    'Select series, or Cancel.';
  rsUpdatingSearchKeys =
    'Updating search keys in %s...';
  rsSearchKeysUpdatedOne =
    'Search keys updated for %d show';
  rsSearchKeysUpdatedMany =
    'Search keys updated for %d shows';
  rsTVmazeAsk =
    'No show in filey''s list, which comes from epguides.com, is called "%s".'
    +
    LineEnding + LineEnding +
    'May filey look up such shows on TVmaze.com? It sends TVmaze only the show''s title, as read from the file name.' + LineEnding + LineEnding + 'You can change this in the Settings menu.';
  rsTVmazeMenu =
    'Look up other shows on TVmaze.com';
  rsTVmazeSearching =
    'Looking for "%s" on TVmaze.com...';
  rsTVmazeUse =
    'TVmaze.com has this show:' + LineEnding + LineEnding +
    '%s' + LineEnding + '%s' + LineEnding + LineEnding +
    'Add it to your shows, and use it for "%s"?';
  rsSelectAShowStatus =
    'SELECT A SHOW';
  rsStillAddingFiles =
    'Still working on the files already added: drop or open these again when it has finished.';
  rsBackHint =
    'Back';
  rsForwardHint =
    'Forward';
  rsGoHint =
    'Open the address in the box (reloads the page showing)';
  rsZapTableHint =
    'Zap %s';
  rsNewFileNamesMenu =
    'New file names';
  rsLookalikesMenu =
    'Look-alikes for  : ? * / " and the rest:   %s';
  rsUnderscoresMenu =
    'Underscores for  : ? * / " and the rest:   %s';
  rsSpacesMenu =
    'Words separated by spaces:  %s';
  rsDotsMenu =
    'Words separated by dots:  %s';
  rsReadmeBack =
    'Back';
  rsReadmeBackHint =
    'Back to the previous document';
  rsAddFilesToRename =
    'Add files to rename';
  rsImagesNotLoaded =
    '%s   (%d of its images could not be loaded)';
  rsStatusOfDbfFiles =
    'Status of DBF files:';
  // Status-bar badges. Exactly one (or none) is placed at the very START
  // of a status line by uDBF.GetDBStatus (and by TForm1's own non-DBF
  // status lines), where TForm1.StatusBarDrawPanel recognises it and
  // paints it as a coloured badge. Leading rather than trailing so it
  // survives when a long status line is clipped at the right edge. Code
  // only ever compares them with themselves, so they can be translated;
  // keep them short, as the badge takes status-bar space.
  rsStatusLocked =
    'LOCKED';
  rsStatusReadOnly =
    'READ-ONLY';
  rsStatusWorkCopy =
    'COPY';
  rsStatsHeader =
    'Episode Parsing Statistics:';
  rsStatsTotalFiles =
    'Total files: %s';
  rsStatsParsedFiles =
    'Files with episode numbers: %s';
  rsStatsValidEpisodes =
    'Valid episode formats: %s';
  rsStatsParseRate =
    'Parse success rate: %.1f%%';
  rsStatsParseRateNA =
    'Parse success rate: n/a (no files loaded)';
  rsStatsValidationRate =
    'Validation success rate: %.1f%%';
  rsStatsValidationRateNA =
    'Validation success rate: n/a (no episode numbers found)';
  rsStatsTitle =
    'Episode Statistics';
  rsExtractingResourceFiles =
    'Extracting resource files';
  rsExtractingFile =
    'Extracting: %s';
  rsExtractingFileTo =
    'Extracting %s to %s';
  rsSourcePosition =
    '%s Ln %s/%s Col %s';
  rsMKVNotUpdated =
    'These MKV files were renamed, but the title, subtitle flags and release group inside them could not be updated: %d';
  rsMKVNotUpdatedGVfs =
    'They are on a network folder opened through the file manager, which does not allow changing part of a file. Mount the share as a folder instead (for example with mount -t cifs) and open it from there.';
  rsMKVProgress =
    '%s: %d of %d...';
  rsReadingMKVTracks =
    'Reading MKV subtitle tracks';
  rsUpdatingMKVTitles =
    'Updating MKV titles and subtitles';
  rsShowsEmptyReadOnly =
    '%s %s is empty and read-only because %s, so the shows list cannot be imported.';
  rsNoInternetCannotShow =
    'No internet connection, so %s cannot be shown.';
  rsAttributionHtml =
    '<div>Attribution:</div><div>TV Icon made by %s from %s</div>';
  rsReady =
    'Ready';
  rsMKVMergeNotFound =
    'Warning: mkvmerge not found or would not run at %s';
  rsZapping =
    'ZAPPING...';
  rsZapCancelled =
    'Zap cancelled.';
  rsFileyClosing =
    'Filey is closing.';
  rsShowsImportCancelled =
    'Show list import cancelled. It will be imported again the next time filey starts.';
  rsShowsStillEmpty =
    'SHOWS.DBF is still empty: "%s" could not be downloaded or read.';
  rsCompressingLabel =
    'Compressing: %s';
  rsCompressingStatus =
    'Compressing %s';
  rsCopiedCommand =
    'Copied: %s  - paste it into a terminal (Ctrl+Shift+V) and press Enter';
  rsCaptionAppImage =
    ' (AppImage)';
  // Form texts (uMain.lfm's actions, buttons, menus; grid column titles),
  // set by TForm1.TranslateFormTexts.
  rsActOpen =
    '&Open';
  rsActOpenHint =
    'Add Files to List';
  rsActExit =
    'E&xit';
  rsActExitHint =
    'Exit Program';
  rsActClear =
    'Clear';
  rsActClearHint =
    'Clear the file list';
  rsActRenameMatches =
    'Rename Matched Files';
  rsActZap =
    'Zap Shows and Episodes, rebuild from new "allshows.txt"';
  rsActMeasure =
    'Count Widest Chars in Fields';
  rsActMemoToEpsHint =
    'Copy Eps to DBF';
  rsActLookupEps =
    'Lookup Episode Names';
  rsActReadOnly =
    'Toggle ALLSHOWS.DBF ReadOnly';
  rsActFormFonts =
    'Change Main &Font';
  rsActFormFontsHint =
    'Change Main Font';
  rsCancel =
    'Cancel';
  rsActFilterEditCancelHint =
    'Clear Filter Edit Text';
  rsActSelect =
    '&Select This Show';
  rsActSelectHint =
    'Select This Show';
  rsActShowAllEpisodes =
    '&Show All Episodes';
  rsActSourceCodeFont =
    'Source Code Font';
  rsActFind =
    '&Find';
  rsActToggleStatusBar =
    'Toggle StatusBar';
  rsBtnGo =
    'Go!';
  rsBtnCopyEps =
    'Copy Eps Listed Here to the Episodes Tab';
  rsBtnUndo =
    'Undo Renaming of Selected Files';
  // The same button once rows are ticked; %d: how many.
  rsBtnUndoMany =
    'Undo Renaming of %d Files';
  rsBtnUndoOne =
    'Undo Renaming of %d File';
  rsBtnOpenReadme =
    'Open README2.HTML in Default Browser';
  rsClickToOpenUrlHint =
    'Click to Open URL';
  rsShowsFilterHint =
    'Type TV show Title, then click Select This Show';
  rsMenuFile =
    '&File';
  rsMenuNewShowsDatabase =
    '&New Shows Database';
  rsMenuSettings =
    '&Settings';
  rsMenuTools =
    '&Tools';
  rsMenuChangeMainFonts =
    'Change Main &Fonts';
  rsMenuChangeStatusBarFont =
    'Change &StatusBar Font';
  rsMenuShowDBFsStatus =
    'Show Status of DBF files';
  rsMenuShowEnv =
    'Show &Environment Variables';
  rsMenuToggleReadOnly =
    '&Toggle ALLSHOWS.DBF ReadOnly';
  rsMenuToggleUnique =
    'Toggle &UNIQUE shows, and re-index';
  rsMenuMeasure =
    'Count &Widest Chars in Fields';
  rsMenuZipSources =
    '&ZIP Source Code';
  rsMenuZipSourcesHint =
    'Compress source files into ZIP file, to add as internal resource';
  rsMenuEditShow =
    '&Edit This Show';
  rsMenuDeleteShow =
    'Delete This Show';
  rsMenuInsertShow =
    'Insert A Show';
  rsMenuToggleHidden =
    'Toggle Hidden Fields';
  rsMenuEditEpisode =
    '&Edit Episode';
  rsColInfo =
    'Info';
  rsColValue =
    'Value';
  rsColTitle =
    'Title';
  rsColEpNum =
    'Ep Num';
  rsColEpName =
    'Ep Name';
  rsColDirectory =
    'Directory';
  rsColFrom =
    'From';
  rsColTo =
    'To';
  rsColDateTime =
    'Date/Time';
  rsColUndo =
    'Undo';
  rsColSearchThis =
    'Search This';
  rsColLookupDate =
    'Lookup Date';
  rsColHidden =
    'Hidden';
  rsColSortKey =
    'Sort Key';
  rsColFromName =
    'From Name';
  rsColFromPath =
    'From Path';
  rsColNameAndPath =
    'Name and Path';
  rsColHeight =
    'Height';
  rsColAudioChannels =
    'Audio Channels';
  rsColCodec =
    'Codec';
  rsColGroup =
    'Group';
  rsColExtension =
    'Extension';
  rsColSubtitles =
    'Subtitles';
  rsColToPath =
    'To Path';
  rsColTreeLevel =
    'Tree Level';
  rsColSortOrder =
    'Sort Order';

  // Tab captions (uMain.lfm's tabsheets), set by TForm1.TranslateFormTexts.
  rsTabFiles =
    'Files';
  rsTabAllShows =
    'AllShows';
  rsTabEpisodes =
    'Episodes';
  rsTabBrowser =
    'Browser';
  rsTabMemo =
    'Memo';
  rsTabProgress =
    'Progress';
  rsTabUndo =
    'Undo';
  rsTabAbout =
    'About';
  rsTabLicense =
    'License';
  rsTabPrivacy =
    'Privacy';
  rsTabSourceCode =
    'SourceCode';
  rsTabReadme =
    'Readme';
  rsTabInfo =
    'Info';

  // Settings > Language. The languages themselves are listed in their own
  // words (uLanguage.FILEY_LANGUAGES), so they are not here.
  rsLanguageMenu =
    'Language';
  rsLanguageAutomatic =
    'Automatic (system language: %s)';
  rsLanguageChanged =
    'Language: %s. Texts already on screen change the next time filey starts.';

  // --- uUtils ----------------------------------------------------------------
  rsChangeFonts =
    'Change Fonts';
  rsCannotRemoveOldBackup =
    'Unable to remove old backup file "%s"!';
  rsCannotRenameFile =
    'Unable to rename file "%s" to "%s"!';
  rsCannotBackupFile =
    'Unable to backup file "%s" to "%s"!';
  rsInformation =
    'Information';

  // --- uManagedUtils ---------------------------------------------------------
  rsOKButton =
    '&OK';
  rsFileMissing =
    'Missing: %s';
  rsUnexpectedHttpStatus =
    'Unexpected Status: %d';
  rsDontShowAgain =
    'Don''t show this message again';

  // --- uDBF ------------------------------------------------------------------
  rsDbStatusRecNo =
    'RecNo:';
  rsDbStatusSort =
    'Sort:';
  rsDbStatusFilter =
    'Filter:';
  rsDbStatusUnique =
    'Unique';
  rsDbStatusRecs =
    'Recs:';
  rsDbStatusSelectHelp =
    'Select All (Ctrl+A), Select None (Ctrl+Z)';
  rsOpDeleteRecord =
    'delete this record';
  rsOpEditRecord =
    'edit this record';
  rsOpAddRecord =
    'add a record';
  rsRecordLocked =
    'Record %d of %s is locked by another user or program. Try again in a moment.';
  rsCannotOpReadOnly =
    'Cannot %s: %s is read-only because %s.';
  rsReasonOpenExclusively =
    'another program has it open exclusively';
  rsReasonDriveNotReady =
    'the drive is not ready (no disc, or the media was removed)';
  rsReasonCannotRead =
    'it cannot be read (%s)';
  rsReasonWriteProtected =
    'the disc or drive is write-protected';
  rsReasonPreventingChanges =
    'another program has it open and is preventing changes';
  rsReasonFolderNotWritableWin =
    'its folder cannot be written to (optical disc, read-only share, or folder permissions)';
  rsReasonMarkedReadOnly =
    'the file is marked read-only (Properties > Read-only)';
  rsReasonNoPermission =
    'you do not have permission to change it';
  rsReasonCannotOpenForWriting =
    'it cannot be opened for writing (%s)';
  rsReasonMountedReadOnly =
    'the disc or drive is mounted read-only';
  rsReasonFileBusy =
    'the file is busy';
  rsReasonFolderNotWritable =
    'its folder cannot be written to (read-only share or folder permissions)';
  rsHintReadOnlyBecause =
    'Read-only: %s cannot be changed because %s.';
  rsHintReadOnlyByProgram =
    'Read-only: %s has been set read-only by the program.';
  rsHintReadOnlyCodepage =
    'Read-only: %s uses a language driver (codepage) that is not available, so it can only be read.';
  rsHintWorkingCopy =
    'Working copy: the original %s in "%s" is read-only (%s), so it was copied to "%s". Changes are NOT saved back to the original.';

  // --- uDBFManager -----------------------------------------------------------
  rsNoExclusiveAccess =
    'Could not get exclusive access to "%s" to %s. Close any other running program that has this table open, then try again.';
  rsOpCreateIndex =
    'create index %s';
  rsOpDropIndex =
    'drop index %s';
  rsOpPackTable =
    'pack the table';
  rsOpZapTable =
    'empty (zap) the table';

  // --- uOSDetector -----------------------------------------------------------
  rsInstallHintPrefix =
    'Install with: ';
  rsInstallPackageHint =
    'Install the "%s" package with your package manager';
  rsAlreadyThere =
    'It is already there.';
  rsFileNoLongerAt =
    'The file is no longer at "%s".';
  rsCouldNotCreateDir =
    'Could not create "%s".';
  rsCouldNotMoveIt =
    'Could not move it: %s.';
  rsCouldNotCopyItTo =
    'Could not copy it to "%s".';
  rsCouldNotMoveIntoPlace =
    'Could not move it into place: %s.';
  rsOnlyLinuxAppImagesMoved =
    'Only AppImages on Linux are moved.';

  // --- uBrowser --------------------------------------------------------------
  rsTooLarge =
    'Too large (over %d MB)';
  rsDownloadStopped =
    'Stopped';
  rsServerAnswered =
    'The server answered %d %s';

  // --- uTerminal -------------------------------------------------------------
  rsTermPressEnter =
    'filey: press Enter to run this command.';
  rsTermEditFirst =
    'You can edit it first, or press Ctrl+C to cancel.';
  rsTermDone =
    'Done. filey will check for the program again.';
  rsTermExitCode =
    'The command ended with exit code';
  rsTermPressEnterToClose =
    'Press Enter to close this window.';
  rsTermLinuxOnly =
    'Opening a terminal is only done on Linux.';
  rsTermNoCommand =
    'There is no command to run.';
  rsTermNoTerminal =
    'No terminal program was found.';
  rsTermNoBash =
    'bash was not found, so the command cannot be typed in for you.';
  rsTermCouldNotStart =
    'Could not start %s: %s';

  // --- uCmdLine --------------------------------------------------------------
  rsCmdLicenseSummary =
    'License GPLv2+: GNU GPL version 2 or later <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>,'
    + LineEnding + 'with an exception for OpenSSL (see filey --license).';
  rsCmdNoWarranty =
    'This is free software: you are free to change and redistribute it.' +
    LineEnding + 'There is NO WARRANTY, to the extent permitted by law.';
  rsCmdVersionUnknown =
    '(version unknown)';
  rsCmdHelp =
    'Usage: %0:s [option]' + LineEnding + LineEnding +
    'With no option, the %0:s window opens.' + LineEnding +
    LineEnding + 'Options:' + LineEnding +
    '  --version   show the version and licence summary, then exit' +
    LineEnding + '  --license   show the full licence text, then exit' +
    LineEnding + '  --help      show this help, then exit' + LineEnding;
  rsCmdLicenseUnreadable =
    '%s: the licence text could not be read from this executable.';

implementation

end.
