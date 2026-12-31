{ Filey - uShowsFilter.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uShowsFilter

   Finding a show in SHOWS.DBF by filtering it: the exact filter (a title's
   Key in SEARCHTHIS, as a whole key or anywhere), the broad one (the text anywhere in TITLE or
   DIRECTORY, case ignored, so "Reacher" also lists "Preacher"), Find,
   which tries the first and falls back to the second, and FirstMatching,
   which picks what Select-a-Show starts with.

   These were TForm1 methods (FindMyTitle, FilterShowsOnExactTitle,
   FilterShowsOnTitleDir, FirstMatchingShowsFilter), with their state in
   the form and in g.ExactFind. SHOWS.DBF stays the form's: TShowsFilter
   works on the table entry it is given. Tested in tests/tcShowsFilter.pas.

   The filters run once per SHOWS.DBF record on every keystroke in the
   AllShows filter box - three or four passes over ~13,700 records - so each
   does as little per record as it can: fields by remembered position
   (Field), not FieldByName; the filter text lower-cased once (NeedleLower),
   not per record; and the filter's description set by whoever switches
   the filter on, not rewritten for every record. Substring tests use
   plain Pos on UTF-8: UTF-8 is self-synchronising, so a byte match of
   valid UTF-8 text is always a match of whole characters, and only "found
   or not" is needed, not UTF8Pos's character index.
============================================================================== }

unit uShowsFilter;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, uDBF, uTableFields;

type
  PDBRecord = ^TDBRecord;

  TShowsFilter = class
  private
    FDirIdx, FSearchIdx, FTitleIdx: Integer;
    FExactFind, FExactNeedle: String;
    FExactWhole: Boolean;
    FFields: TTableFields;
    FNeedleLo, FNeedleSrc: String;
    FShows: PDBRecord;
    function Field(DataSet: TDataSet; var AIdx: Integer;
      const AName: String): TField;
    function NeedleLower: String;
    function OnlyMatch(out ATitle: String): Integer;

  public
    // AShows: the form's SHOWS.DBF entry, read on every call. AFields gives
    // the found show's title.
    constructor Create(AShows: PDBRecord; AFields: TTableFields);
    // OnFilterRecord handlers. ExactTitle: SEARCHTHIS holds the Key that
    // Find was given - as one of its whole keys, or anywhere, depending on
    // which pass Find is making. TitleOrDir: TITLE or DIRECTORY holds aFilterText,
    // case ignored; an empty aFilterText matches none, as it always has.
    procedure ExactTitle(DataSet: TDataSet; var Accept: Boolean);
    // The show AText names. SHOWS is filtered on its Key: first as a whole
    // key (SEARCHTHIS is '|title key|folder key|'), and when no show has
    // it whole, anywhere in SEARCHTHIS. Exactly one show matching gives
    // that show's title. A whole key comes first so that "Arrow" is Arrow,
    // not also "Allen v. Farrow"; anywhere still finds "The Office (US)"
    // from "the office". Otherwise SHOWS is left filtered broadly on AText
    // (the candidates Select-a-Show would offer) and the first of them is
    // given - '' when there are none.
    //   AWholeKeyFirst False skips the whole-key pass: today's rule
    // alone, for the AllShows filter box. A partial word ("doct") is never
    // a whole key, so there every keystroke would pay for a pass over the
    // whole table, and only the grid's filter is wanted, not the one show.
    function Find(const AText: String;
      AWholeKeyFirst: Boolean = True): String;
    // The first of ShowSearchCandidates(ATitle, AFolder) - the list's
    // title, then its folder name, shortened word by word - that some show
    // broadly matches, with SHOWS left filtered on it; '' when none does.
    function FirstMatching(const ATitle, AFolder: String): String;
    // Whether some show has AText's Key whole: Find's first pass, without
    // changing what SHOWS is left filtered on.
    function HasWhole(const AText: String): Boolean;
    procedure TitleOrDir(DataSet: TDataSet; var Accept: Boolean);
  end;

implementation

uses
  LazUTF8, dbf, uEpisodeMatching, uManagedUtils, uUtils;

constructor TShowsFilter.Create(AShows: PDBRecord; AFields: TTableFields);
begin
  inherited Create;
  FShows := AShows;
  FFields := AFields;
end;

procedure TShowsFilter.ExactTitle(DataSet: TDataSet; var Accept: Boolean);
begin
  Accept := True;
  if not DataSet.Active then Exit;
  // Both sides are Key output (FExactFind := AText.Key in Find; SEARCHTHIS
  // holds the Key of the title and of the directory), already upper-cased
  // and normalised the same way, so an exact byte match is the right test
  // - case-folding both again per record bought nothing. A key never
  // holds '|', so '|' + key + '|' is one of SEARCHTHIS's keys, whole. An
  // empty key matches nothing either way (Pos('', s) is 0; and '||' would
  // be a show with no folder key).
  if FExactWhole then Accept :=
      (FExactFind <> '') and
      (Pos(FExactNeedle, Field(DataSet, FSearchIdx,
      'SEARCHTHIS').AsString) > 0)
  else
    Accept := Pos(FExactFind, Field(DataSet, FSearchIdx,
      'SEARCHTHIS').AsString) > 0;
end;

// DataSet's field AName, by the position remembered in AIdx (plus one, so
// 0 means not looked up yet). The positions are fixed by SHOWS.DBF's
// schema (DbfMatchesSchema enforces it), so they stay right even when the
// table is closed and reopened (ZapPackTable), which frees and recreates
// the TField objects themselves - which is why positions are remembered
// here, not TFields. The name check is a short, case-sensitive compare
// and falls back to FieldByName if anything ever does move.
function TShowsFilter.Field(DataSet: TDataSet; var AIdx: Integer;
  const AName: String): TField;
begin
  if (AIdx > 0) and (AIdx <= DataSet.FieldCount) then
  begin
    Result := DataSet.Fields[AIdx - 1];
    if Result.FieldName = AName then Exit;
  end;
  Result := DataSet.FieldByName(AName);
  AIdx := Result.Index + 1;
end;

function TShowsFilter.Find(const AText: String;
  AWholeKeyFirst: Boolean): String;
var
  db: TDbf;
  Guard: TDataLayoutGuard;
begin
  Result := '';
  db := FShows^.aDB;
  Guard := TDataLayoutGuard.Create(db);
  FExactFind := AText.Key; //standardize Title with KEY stringhelper
  FExactNeedle := '|' + FExactFind + '|';
  // Set once here; the filter used to set it for every record.
  FShows^.aFilterDescription := FExactFind;
  db.OnFilterRecord := @ExactTitle;
  db.Filtered := True;
  // The filter changed what ExactRecordCount reports.
  FShows^.aRecCountDirty := True;
  FExactWhole := AWholeKeyFirst;
  if (OnlyMatch(Result) = 0) and AWholeKeyFirst then
  begin
    // No show has it as a whole key: anywhere, as before.
    FExactWhole := False;
    OnlyMatch(Result);
  end;
  if Result <> '' then Exit;
  // This ensures the Grid is populated with all potential candidates
  // (Reacher, Preacher, etc) just in case we need to show the dialog.
  FShows^.aFilterDescription := 'TITLE';
  FShows^.aFilterText := Trim(UTF8UpperCase(AText));
  db.OnFilterRecord := @TitleOrDir;
  db.Filtered := True;
  FShows^.aRecCountDirty := True; // filter changed again
  db.First;
  Result := FFields.ShowsTitle;
  DebugLog('TShowsFilter.Find, Result= ' + Result);
end;

function TShowsFilter.FirstMatching(const ATitle, AFolder: String): String;
var
  db: TDbf;
  Guard: TDataLayoutGuard;
  sCandidate: String;
begin
  Result := '';
  db := FShows^.aDB;
  if not Assigned(db) then Exit;
  Guard := TDataLayoutGuard.Create(db);
  for sCandidate in ShowSearchCandidates([ATitle, AFolder]) do
  begin
    FShows^.aFilterDescription := 'TITLE';
    FShows^.aFilterText := Trim(UTF8UpperCase(sCandidate));
    db.OnFilterRecord := @TitleOrDir;
    db.Filtered := True;
    db.First;
    if not db.EOF then Exit(sCandidate);
  end;
end;

function TShowsFilter.HasWhole(const AText: String): Boolean;
var
  bWasFiltered: Boolean;
  db: TDbf;
  Guard: TDataLayoutGuard;
  OldOnFilter: TFilterRecordEvent;
begin
  Result := False;
  db := FShows^.aDB;
  if not Assigned(db) or not db.Active then Exit;
  Guard := TDataLayoutGuard.Create(db);
  bWasFiltered := db.Filtered;
  OldOnFilter := db.OnFilterRecord;
  FExactFind := AText.Key;
  FExactNeedle := '|' + FExactFind + '|';
  FExactWhole := True;
  try
    db.OnFilterRecord := @ExactTitle;
    db.Filtered := True;
    db.First;
    Result := not db.EOF;
  finally
    db.OnFilterRecord := OldOnFilter;
    db.Filtered := bWasFiltered;
    FShows^.aRecCountDirty := True;
  end;
end;

// aFilterText, lower-cased - worked out again only when aFilterText
// changes. aFilterText is set in several places, so this notices the
// change itself rather than relying on each of them. While it is
// unchanged, FNeedleSrc shares its string, and comparing two references to
// the same string returns at once without reading the text.
function TShowsFilter.NeedleLower: String;
begin
  if FNeedleSrc <> FShows^.aFilterText then
  begin
    FNeedleSrc := FShows^.aFilterText;
    FNeedleLo := UTF8LowerCase(FNeedleSrc);
  end;
  Result := FNeedleLo;
end;

// How many shows the filter now lets through, counting no further than two;
// ATitle the one show's title when there is exactly one, else ''.
// Exactly one match means a first one and no second. This stops at the
// second match instead of counting them all: ExactRecordCount walks the
// whole table through the filter, on every keystroke. After Next runs off
// the end, the one match is still the current record. (The extra scroll
// is cheap: Find's guard has controls disabled, so SHOWS' scroll handlers
// return at once.)
function TShowsFilter.OnlyMatch(out ATitle: String): Integer;
var
  db: TDbf;
begin
  ATitle := '';
  db := FShows^.aDB;
  db.First; // filters again, with the filter's settings as they now are
  if db.EOF then Exit(0);
  ATitle := FFields.ShowsTitle;
  db.Next;
  if db.EOF then Exit(1);
  ATitle := '';
  Result := 2;
end;

procedure TShowsFilter.TitleOrDir(DataSet: TDataSet; var Accept: Boolean);
var
  sNeedle: String;
begin
  // Broad match: keep the list populated with anything containing the
  // string, so "Preacher" shows when "Reacher" isn't exactly what was
  // wanted. An empty filter text matches nothing (Pos('', s) is 0).
  sNeedle := NeedleLower;
  Accept := (Pos(sNeedle, UTF8LowerCase(Field(DataSet, FTitleIdx,
    'TITLE').AsString)) > 0) or
    (Pos(sNeedle, UTF8LowerCase(Field(DataSet, FDirIdx,
    'DIRECTORY').AsString)) > 0);
end;

end.
