{ Filey - uRenameEngine.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uRenameEngine

   The rules of a rename run, apart from the window and the tables: which
   rows are renamed, skipped or end the run (DecideRenameRow), and the
   rename of one file itself, with its safety checks (RenameEpisodeFile).
   Moved out of TForm1 (uMain), whose RenameThisList and RenameListItem
   keep the parts that need the form: reading LIST.DBF/LOG.DBF, asking the
   user, the status bar and messages, the Undo log, and the MKV edits.

   No form, no tables, no dialogs: tested on its own in
   tests/tcRenameEngine.pas.
  ============================================================================== }

unit uRenameEngine;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, System.UITypes, uManagedUtils, uUtils;

type
  // One rename run's state, passed from row to row.
  TRenameOperationState = record
    // The answer to the last "Rename?" question. mrAll, once given, is
    // kept for the rest of the run, so nothing more is asked.
    buttonSelected: TModalResult;
    // The current row: the file's present name (From, in FromPath) and the
    // name it is to get (sTo, in ToPath).
    From, sTo, CurDB: String;
    FromPath, ToPath: TFilePath;
    // Set when the user stops the run (Cancel, or closing the question).
    IsCancel: Boolean;
    // Files renamed, and rows skipped, so far.
    CopiedCount, SkipCount: Integer;
    // How many rows the user has still to be asked about, the current one
    // included: what an answer of All would rename. Set before the run
    // (counting the rows HasRenameNames is True for); DecideRenameRow
    // counts it down.
    AskCount: Integer;
  end;

  // What DecideRenameRow says to do with a row.
  TRenameDecision = (
    rdRename,  // rename it
    rdSkip,    // leave it (counted in SkipCount when it is a real skip)
    rdStop);   // stop the run (IsCancel is set)

  // What RenameEpisodeFile did. Everything but roRenamed adds to SkipCount.
  TRenameOutcome = (
    roRenamed,          // done
    roNothingToRename,  // the row has no old or no new name
    roSourceMissing,    // the file isn't there any more
    roFolderMissing,    // the folder it was to be renamed in isn't there
    roTargetExists,     // a file of the new name is already there
    roFailed);          // the system refused; AOSError says why

  // Asks the user whether to rename AFrom to ATo: mrYes, mrNo, mrAll,
  // mrCancel, or mrNone if the question was closed. ACount: how many files
  // All would rename, this one included.
  TConfirmRenameFunc = function(const AFrom, ATo: String;
    ACount: Integer): TModalResult of object;

// Fills Op's current row from a table row's FROM, FROMPATH, TO and TOPATH,
// trimmed. AIsUndo (a LOG.DBF row): the names go the other way round, so
// the file gets its old name back.
procedure LoadRenameRow(var Op: TRenameOperationState;
  const AFrom, AFromPath, ATo, AToPath: String; AIsUndo: Boolean);

// True if Op's current row has both an old and a new name. The user is
// only asked about such rows.
function HasRenameNames(const Op: TRenameOperationState): Boolean;

// Whether to rename Op's current row. A row without both names is skipped
// without asking. Otherwise the user is asked through AConfirm, unless
// they already answered All. No adds to SkipCount; Cancel or closing the
// question stops the run.
function DecideRenameRow(var Op: TRenameOperationState;
  AConfirm: TConfirmRenameFunc): TRenameDecision;

// The full paths Op's current row renames between. The new name goes in
// the same folder as the old one: TOPATH is that folder too (the folder
// rename moves both together).
procedure RenamePaths(const Op: TRenameOperationState;
  out AFullFrom, AFullTo: String);

// Renames Op's current file, after checking that it is still there, that
// its folder is, and that nothing of the new name is already there - on
// Linux rename() would replace it without asking. A change of letter case
// alone is allowed. Adds to Op's CopiedCount or SkipCount. AOSError is the
// system's error code for roFailed (0 otherwise).
function RenameEpisodeFile(var Op: TRenameOperationState;
  out AOSError: Integer): TRenameOutcome;

// Some Usenet downloads come as a video file named with 8 digits alone
// (20112410.mkv) and an .nfo beside it that starts with the same digits
// and then gives the real name ("20112410 The.Flash.2014.S08E01....nfo").
// TForm1.DealWithSpecialFiles renames both to that real name.

// True if ANameOnly (a file name without its extension) is 8 digits alone.
function IsUsenetNumberName(const ANameOnly: String): Boolean;
// The real name an .nfo carries for ANumber's files: what follows ANumber
// at the start of ANfoNameOnly (its name without the extension), trimmed.
// '' if ANfoNameOnly doesn't start with ANumber or has nothing after it.
function UsenetNfoTarget(const ANumber, ANfoNameOnly: String): String;

implementation

function DecideRenameRow(var Op: TRenameOperationState;
  AConfirm: TConfirmRenameFunc): TRenameDecision;
begin
  // Shouldn't be renamed. A new name that is already taken is caught in
  // RenameEpisodeFile (RenameWouldReplace), per file, after the question.
  if not HasRenameNames(Op) then
  begin
    Inc(Op.SkipCount);
    Exit(rdSkip);
  end;
  if Op.buttonSelected <> mrAll then Op.buttonSelected :=
      AConfirm(Op.From, Op.sTo, Op.AskCount);
  Dec(Op.AskCount);
  // mrCancel is the Cancel button, which the dialog previously did not
  // offer at all - so this test could never fire and a 200-file run could
  // not be stopped. mrNone is what ShowModal returns when the dialog is
  // dismissed via the window close box; it used to match none of the
  // tests below, so that file was neither renamed nor counted as skipped
  // and simply vanished from the tally. Both now mean "stop", and
  // Op.IsCancel makes the caller's loop agree.
  if Op.buttonSelected in [mrCancel, mrNone] then
  begin
    Op.IsCancel := True;
    Exit(rdStop);
  end;
  if Op.buttonSelected in [mrYes, mrAll] then Exit(rdRename);
  // mrNo counts as a skip. Any other answer (the dialog offers none)
  // leaves the row alone without counting it, as it always has.
  if Op.buttonSelected = mrNo then Inc(Op.SkipCount);
  Result := rdSkip;
end;

function HasRenameNames(const Op: TRenameOperationState): Boolean;
begin
  Result := (Op.From <> '') and (Op.sTo <> '');
end;

function IsUsenetNumberName(const ANameOnly: String): Boolean;
var
  c: char;
begin
  Result := Length(ANameOnly) = 8;
  if Result then for c in ANameOnly do if not (c in ['0'..'9']) then
        Exit(False);
end;

procedure LoadRenameRow(var Op: TRenameOperationState;
  const AFrom, AFromPath, ATo, AToPath: String; AIsUndo: Boolean);
begin
  Op.From := Trim(AFrom);
  Op.FromPath := Trim(AFromPath);
  Op.sTo := Trim(ATo);
  Op.ToPath := Trim(AToPath);
  // reverse TO/FROM fields
  if AIsUndo then
  begin
    SwapString(Op.From, Op.sTo);
    SwapString(Op.FromPath.Value, Op.ToPath.Value);
  end;
end;

function RenameEpisodeFile(var Op: TRenameOperationState;
  out AOSError: Integer): TRenameOutcome;
var
  sFullFrom, sFullTo: String;
begin
  AOSError := 0;
  if (Op.FromPath + Op.From = EmptyStr) or (Op.ToPath + Op.sTo = EmptyStr) then
    Result := roNothingToRename
  else
  begin
    RenamePaths(Op, sFullFrom, sFullTo);
    if not FileExists(sFullFrom) then Result := roSourceMissing
    else if not DirectoryExists(Op.ToPath.Value) then Result := roFolderMissing
    // Never replace a file that is already there. On Linux rename()
    // overwrites without asking, so two files in one run given the same
    // new name, or an Undo whose old name has since been reused, destroyed
    // a file - for every row at once after "Yes to All". (Windows refuses
    // on its own.)
    else if RenameWouldReplace(sFullFrom, sFullTo) then
      Result := roTargetExists
    // Full paths: no SetCurrentDir, which is shared by every thread of the
    // process - ffprobe and mkvmerge workers among them.
    else if RenameFile(sFullFrom, sFullTo) then Result := roRenamed
    else
    begin
      // Captured HERE, immediately: anything run after it resets the
      // process-wide last-error value.
      AOSError := GetLastOSError;
      Result := roFailed;
    end;
  end;
  // Counted once, here, whatever the outcome.
  if Result = roRenamed then Inc(Op.CopiedCount)
  else
    Inc(Op.SkipCount);
end;

procedure RenamePaths(const Op: TRenameOperationState;
  out AFullFrom, AFullTo: String);
begin
  AFullFrom := CombinePath(Op.FromPath, Op.From);
  AFullTo := CombinePath(Op.FromPath, Op.sTo);
end;

function UsenetNfoTarget(const ANumber, ANfoNameOnly: String): String;
begin
  Result := '';
  if (ANumber = '') or (Copy(ANfoNameOnly, 1, Length(ANumber)) <> ANumber) then
    Exit;
  Result := Trim(Copy(ANfoNameOnly, Length(ANumber) + 1, MaxInt));
end;

end.
