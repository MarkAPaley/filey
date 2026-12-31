{ Filey - uNewName.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uNewName

   How a new file name is built from its parts: the title, episode number
   and name, and the labels ffprobe gave (ComposeNewName); what stands in
   for the characters Windows forbids in a name (ApplyReservedCharStyle);
   and the release group put back on the end (AppendReleaseGroup).

   These were TForm1 methods that read LIST.DBF's current record and the
   File menu's New file names settings (g.WordSeparator,
   g.ReservedCharStyle) themselves; now the form passes them in. Tested in
   tests/tcNewName.pas.
============================================================================== }

unit uNewName;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

type
  // What goes in place of the characters Windows forbids in file names
  // (: ? * / \ | < > "), in a new file name: look-alikes (꞉ ？ ∗ ∕ ∖ ǀ ‹ ›
  // and curly quotes; uManagedUtils.RESERVED_LOOKALIKES), or '_'. File
  // menu > New file names; ini: [Main] ReservedCharacters = lookalike |
  // underscore.
  TReservedCharStyle = (rcsLookalike, rcsUnderscore);
  // What separates the words and parts of a new file name. Settings menu > New
  // file names; ini: [Main] WordSeparator = space | dot.
  TWordSeparator = (wsSpace, wsDot);

  // A new name's parts, as LIST.DBF keeps them for a file. Any may be ''.
  TNameParts = record
    Title, EpNum, EpName: String;
    Notes: String; // the user's own, in their {braces} (uUtils.SplitNotes)
    Height, Codec, AudioChan, Subtitles: String; // from ffprobe
    Extension: String; // with its dot: '.mkv'
  end;

// AText with the characters Windows forbids replaced by their look-alikes
// (quotes as opening or closing curly quotes), for rcsLookalike; unchanged
// for rcsUnderscore, where FixWinFileName makes them '_' later.
function ApplyReservedCharStyle(const AText: String;
  AStyle: TReservedCharStyle): String;

// A show title taken from a file name, with its words capitalised the way
// titles are, so that a show's files get the same title however each was
// named. The small words (of, the, and...) are lower case unless first or
// last. A word with capitals past its first letter (NCIS, McLeod) is kept.
//   'days.of.our.lives', 'Days Of Our Lives'
//     -> 'Days.of.Our.Lives', 'Days of Our Lives'
function CapitalizeTitle(const ATitle: String): String;

// The new name: AParts' non-blank parts in order, the height with 'p'
// after it, joined by ASeparator, then the extension; made safe for a file
// name (FixWinFileName). AFromFileName: the title and episode name were
// parsed from the old file name, so their scene-style dots
// ("Valles.Marineris") become spaces when ASeparator is wsSpace.
// The notes keep their own spaces and dots, whatever ASeparator is.
// An episode's title is also capitalised (CapitalizeTitle); a file with no
// EpNum may be any clip, and keeps its own.
//   Title 'Face/Off', EpNum 'S01E01', Height '1080', Extension '.mkv',
//   wsDot, rcsUnderscore -> 'Face_Off.S01E01.1080p.mkv'
function ComposeNewName(const AParts: TNameParts;
  ASeparator: TWordSeparator; AStyle: TReservedCharStyle;
  AFromFileName: Boolean): String;

// ABaseName with '-' and the release group guessed from AOriginalName (the
// file's name before renaming) put before its extension; unchanged when
// there is none. ABaseName itself, filey's own new name, has no group to
// find, and the user's {notes} in AOriginalName are never taken for one.
//   'Show.S01E01.mkv', 'Show.S01E01.720p.HDTV.x264-KILLERS.mkv'
//     -> 'Show.S01E01-KILLERS.mkv'
function AppendReleaseGroup(const ABaseName, AOriginalName: String): String;

implementation

uses
  LazUTF8, StrUtils, uManagedUtils, uReleaseGroup, uUtils;

function AppendReleaseGroup(const ABaseName, AOriginalName: String): String;
var
  sExt, sGroup, sNotes, sOriginal, sStem: String;
begin
  Result := ABaseName;
  if ABaseName.IsEmpty then Exit;
  SplitNotes(AOriginalName, sOriginal, sNotes);
  sGroup := GuessReleaseGroup(sOriginal);
  if sGroup.IsEmpty then Exit;
  sExt := ExtractFileExt(ABaseName);
  sStem := Copy(ABaseName, 1, Length(ABaseName) - Length(sExt));
  Result := sb([sStem, '-', sGroup, sExt]);
end;

function ApplyReservedCharStyle(const AText: String;
  AStyle: TReservedCharStyle): String;
var
  bReplaced: Boolean;
  c: char;
  i, j: Integer;
  sb: TSmartStringBuilder;
begin
  // rcsUnderscore: FixWinFileName turns them into '_', as before.
  if AStyle <> rcsLookalike then Exit(AText);
  // Byte by byte: every character replaced is ASCII, and an ASCII byte is
  // never part of a multi-byte UTF-8 character, so the rest pass through
  // untouched.
  sb.SetValue(TStringBuilder.Create(Length(AText) + 16));
  for i := 1 to Length(AText) do
  begin
    c := AText[i];
    if c = '"' then
    begin
      // Opening quote at the start or after a space or an opening
      // bracket; closing quote everywhere else.
      if (i = 1) or (AText[i - 1] in [' ', #9, '(', '[', '{']) then
        sb.Value.Append(QUOTE_OPEN_LOOKALIKE)
      else
        sb.Value.Append(QUOTE_CLOSE_LOOKALIKE);
      Continue;
    end;
    bReplaced := False;
    for j := Low(RESERVED_LOOKALIKES) to High(RESERVED_LOOKALIKES) do
      if RESERVED_LOOKALIKES[j].Reserved = c then
      begin
        sb.Value.Append(RESERVED_LOOKALIKES[j].Lookalike);
        bReplaced := True;
        Break;
      end;
    if not bReplaced then sb.Value.Append(c);
  end;
  Result := sb.Value.ToString;
end;

function CapitalizeTitle(const ATitle: String): String;
const
  SMALL_WORDS: array[0..16] of String = ('a', 'an', 'and', 'as', 'at',
    'but', 'by', 'for', 'from', 'in', 'of', 'on', 'or', 'the', 'to', 'vs',
    'with');
var
  cSep: char;
  i: Integer;
  sFirst, sRest, sWord: String;
  Words: TStringArray;

  function IsLetter(AIndex: Integer): Boolean;
  begin
    Result := (AIndex >= 0) and (AIndex <= High(Words)) and
      (Length(Words[AIndex]) = 1);
  end;

begin
  // The dots of a title with spaces are its own ("Dr. Who").
  if Pos(' ', ATitle) > 0 then cSep := ' '
  else
    cSep := '.';
  Words := ATitle.Split([cSep]);
  for i := 0 to High(Words) do
  begin
    sWord := Words[i];
    if sWord = '' then Continue;
    sFirst := UTF8Copy(sWord, 1, 1);
    sRest := UTF8Copy(sWord, 2, MaxInt);
    if sRest <> UTF8LowerCase(sRest) then Continue;
    // After a dash or colon is like first; "S.W.A.T." has no small words.
    if (i > 0) and (i < High(Words)) and AnsiMatchText(sWord, SMALL_WORDS) and
      not (Words[i - 1].EndsWith('-') or Words[i - 1].EndsWith(':')) and
      not (IsLetter(i) and (IsLetter(i - 1) or IsLetter(i + 1))) then
      Words[i] := UTF8LowerCase(sWord)
    else
      Words[i] := UTF8UpperCase(sFirst) + sRest;
  end;
  Result := string.Join(cSep, Words);
end;

function ComposeNewName(const AParts: TNameParts;
  ASeparator: TWordSeparator; AStyle: TReservedCharStyle;
  AFromFileName: Boolean): String;
var
  Parts: array[0..7] of String;
  i: Integer;
  sb: TSmartStringBuilder;
  sJoined, sPart, sSep: String;

// A title or episode name parsed from a scene-style file name has its
// words joined by dots ("Valles.Marineris", "Part.1"). For the spaces
// style those dots become spaces - but not a dot between two digits
// ("5.1"), and not in what looks like an abbreviation, where every piece
// is a single character ("S.W.A.T."), nor in a name that already has
// spaces. '.' is ASCII, so byte-wise is UTF-8 safe.
  function DotsToSpaces(const AText: String): String;
  var
    bLongPiece: Boolean;
    j, iPieceLen: Integer;
  begin
    Result := AText;
    if (Pos(' ', AText) > 0) or (Pos('.', AText) = 0) then Exit;
    bLongPiece := False;
    iPieceLen := 0;
    for j := 1 to Length(AText) do if AText[j] = '.' then iPieceLen := 0
      else
      begin
        Inc(iPieceLen);
        if iPieceLen >= 2 then bLongPiece := True;
      end;
    if not bLongPiece then Exit;
    for j := 1 to Length(Result) do
      if (Result[j] = '.') and not ((j > 1) and (j < Length(Result)) and
        (Result[j - 1] in ['0'..'9']) and (Result[j + 1] in ['0'..'9'])) then
        Result[j] := ' ';
  end;

  // Runs of ASep (' ' or '.') collapsed to one, and trimmed off both ends.
  function Tidy(const AText: String; ASep: char): String;
  begin
    Result := AText;
    while Pos(ASep + ASep, Result) > 0 do
      Result := StringReplace(Result, ASep + ASep, ASep, [rfReplaceAll]);
    Result := TrimSet(Result, [ASep, ' ']);
  end;

begin
  // In the order they appear in the new name.
  Parts[0] := AParts.Title;
  Parts[1] := AParts.EpNum;
  Parts[2] := AParts.EpName;
  Parts[3] := AParts.Notes;
  Parts[4] := AParts.Height;
  Parts[5] := AParts.Codec;
  Parts[6] := AParts.AudioChan;
  Parts[7] := AParts.Subtitles;
  if ASeparator = wsDot then sSep := '.'
  else
    sSep := ' ';
  for i := 0 to High(Parts) do
  begin
    sPart := Trim(Parts[i]);
    if sPart = '' then Continue;
    if AFromFileName and (i = 0) and (Trim(AParts.EpNum) <> '') then
      sPart := CapitalizeTitle(sPart);
    if i = 4 then sPart := sPart + 'p'; // Height: '1080' -> '1080p'
    sPart := ApplyReservedCharStyle(sPart, AStyle);
    // With underscores, any '/' or '\' is still here, and FixWinFileName
    // would take everything before it for a folder ("Face/Off" ->
    // "Off"); so they become '_' now, as the other characters will.
    sPart := StringReplace(sPart, '/', '_', [rfReplaceAll]);
    sPart := StringReplace(sPart, '\', '_', [rfReplaceAll]);
    // Notes are kept as they were written.
    if i = 3 then
    else if ASeparator = wsDot then
      sPart := Tidy(StringReplace(sPart, ' ', '.', [rfReplaceAll]), '.')
    else
    begin
      // Title and episode name.
      if AFromFileName and (i in [0, 2]) then sPart := DotsToSpaces(sPart);
      sPart := Tidy(sPart, ' ');
    end;
    if sPart = '' then Continue;
    if sb.Value.Length > 0 then sb.Value.Append(sSep);
    sb.Value.Append(sPart);
  end;
  sJoined := sb.Value.ToString;
  // EXTENSION already starts with its dot (".mkv").
  Result := FixWinFileName(sJoined + Trim(AParts.Extension));
end;

end.
