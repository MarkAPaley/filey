{ Filey - uEpisodeImport.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uEpisodeImport

   A show's episode list, from its epguides.com page into EPS.DBF, in two
   steps: AddRows writes the scraped rows (uEpGuideScraping) into
   TEMPEPS.DBF, the episode number made S01E01-style, and CopyNew copies
   into EPS.DBF each one EPS.DBF hasn't got yet (same TITLE and EPNUM,
   case ignored).

   These were TForm1.ParseHTMLToMemo's row loop and actMemoToEpsExecute,
   with g.Title, g.EpNum and g.EpName as their working variables. The form
   keeps fetching the page (SSL setup, the pages fetched ahead), the memo,
   which gets each row as it is stored through OnLine, and refusing a
   read-only EPS.DBF. TEMPEPS.DBF and EPS.DBF stay the form's: TEpisodeImport
   works on the table array it is given. Tested in tests/tcEpisodeImport.pas.
============================================================================== }

unit uEpisodeImport;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, dbf, uDBF, uEpGuideScraping, uEpisodeMatching,
  uTableFields;

type
  TEpisodeLineEvent = procedure(const ALine: String) of object;
  TEpisodePostEvent = procedure(const aDB: TDbf) of object;
  TEpisodeTickEvent = procedure of object;

  TEpisodeImport = class
  private
    FFields: TTableFields;
    FMatcher: TEpisodeMatcher;
    FOnLine: TEpisodeLineEvent;
    FOnPost: TEpisodePostEvent;
    FOnTick: TEpisodeTickEvent;
    FTables: PDBFArray;

  public
    // ATables: the form's tables, read on every call; AFields writes their
    // fields. AMatcher formats the episode numbers.
    constructor Create(ATables: PDBFArray; AFields: TTableFields;
      AMatcher: TEpisodeMatcher);
    // A record in TEMPEPS.DBF for each row, under ATitle, each followed by
    // a new appended one (Clear's, then each row's, is left unposted: the
    // next First cancels it). OnLine gets " EPNUM EPNAME" as stored, which
    // the field widths may have cut.
    procedure AddRows(const ATitle: String; const ARows: TEpGuideRows);
    // Empties TEMPEPS.DBF and appends the record the first row goes in.
    procedure Clear;
    // Appends to EPS.DBF each TEMPEPS.DBF row it hasn't got: HTML entities
    // decoded, spaces and dots taken out of EPNUM, SORTORDER made from all
    // three. A row with no TITLE is given AFallbackTitle (in TEMPEPS.DBF
    // too) first. A row that fails is logged and left out. Returns how many
    // were added. EPS.DBF is read through once, whatever filter is on it,
    // and not searched for each row: that took time with the square of the
    // number of episodes, minutes for a daily show's thousands.
    function CopyNew(const AFallbackTitle: String): Integer;
    property OnLine: TEpisodeLineEvent read FOnLine write FOnLine;
    // Posts each TEMPEPS.DBF row: the form's PostRecord, which says why
    // when it can't. Unset: a plain Post.
    property OnPost: TEpisodePostEvent read FOnPost write FOnPost;
    // After each row AddRows writes: lets the form handle messages.
    property OnTick: TEpisodeTickEvent read FOnTick write FOnTick;
  end;

implementation

uses
  Generics.Collections, LazUTF8, uDBFManager, uManagedUtils, uSmart,
  uUtils;

type
  TEpisodeKeys = specialize THashSet<String>;

// What makes two rows the same episode: TITLE and EPNUM, case ignored.
function EpisodeKey(const ATitle, AEpNum: String): String;
begin
  Result := UTF8LowerCase(Trim(ATitle)) + #9 + UTF8LowerCase(Trim(AEpNum));
end;

constructor TEpisodeImport.Create(ATables: PDBFArray;
  AFields: TTableFields; AMatcher: TEpisodeMatcher);
begin
  inherited Create;
  FTables := ATables;
  FFields := AFields;
  FMatcher := AMatcher;
end;

procedure TEpisodeImport.AddRows(const ATitle: String;
  const ARows: TEpGuideRows);
var
  i: Integer;
  sEpNum, sOut: String;
  TempEps: TDbf;
begin
  TempEps := FTables^[dbTempEps].aDB;
  for i := 0 to High(ARows) do
  begin
    FFields.SetValue(dbTempEps, 'TITLE', ATitle);
    sEpNum := FMatcher.FormatEpStr(ARows[i].EpNum);
    if IsDebugBuild then
      DebugLog(sb(['sEpNum= ', sEpNum, '  sLeft= ', ARows[i].EpNum]));
    FFields.SetValue(dbTempEps, 'EPNUM', sEpNum);
    // Read back from the table, so the memo shows what was actually stored
    // (field widths can truncate).
    sOut := sb([' ', FFields.GetValue(dbTempEps, 'EPNUM')]);
    FFields.SetValue(dbTempEps, 'EPNAME', ARows[i].EpName);
    sOut := sb([sOut, ' ', FFields.GetValue(dbTempEps, 'EPNAME')]);
    if Assigned(FOnLine) then FOnLine(sOut);
    if Assigned(FOnPost) then FOnPost(TempEps)
    else
    begin
      if not (TempEps.State in [dsInsert, dsEdit]) then TempEps.Edit;
      TempEps.Post;
    end;
    TempEps.Append;
    if Assigned(FOnTick) then FOnTick;
  end;
end;

procedure TEpisodeImport.Clear;
begin
  ZapPackTable(FTables^[dbTempEps].aDB);
  FTables^[dbTempEps].aRecCountDirty := True;
  FTables^[dbTempEps].aDB.Append;
end;

function TEpisodeImport.CopyNew(const AFallbackTitle: String): Integer;
var
  Eps, TEps: TDbf;
  EpsGuard, TempEpsGuard: TDataLayoutGuard;
  fDestTitle, fDestEpNum, fDestEpName, fDestSort: TField;
  fSrcTitle, fSrcEpNum, fSrcEpName: TField;
  Keys: TEpisodeKeys; // every episode in EPS.DBF
  KeysOwner: specialize TOwned<TEpisodeKeys>;
  OldIndex, sEpName, sEpNum, sTitle: String;
  WasFiltered, WasReadOnly: Boolean;
begin
  Result := 0;
  TEps := FTables^[dbTempEps].aDB;
  Eps := FTables^[dbEps].aDB;
  TEps.Active := True;
  Eps.Active := True;
  EpsGuard := TDataLayoutGuard.Create(Eps);
  TempEpsGuard := TDataLayoutGuard.Create(TEps);
  fSrcTitle := TEps.FieldByName('TITLE');
  fSrcEpNum := TEps.FieldByName('EPNUM');
  fSrcEpName := TEps.FieldByName('EPNAME');
  fDestTitle := Eps.FieldByName('TITLE');
  fDestEpNum := Eps.FieldByName('EPNUM');
  fDestEpName := Eps.FieldByName('EPNAME');
  fDestSort := Eps.FieldByName('SORTORDER');
  OldIndex := Eps.IndexName;
  WasFiltered := Eps.Filtered;
  WasReadOnly := Eps.ReadOnly;
  Keys := KeysOwner.Own(TEpisodeKeys.Create);
  try
    // In the order they are stored, the quickest to read.
    Eps.IndexName := '';
    Eps.Filtered := False;
    Eps.ReadOnly := False;
    Eps.First;
    while not Eps.EOF do
    begin
      Keys.Add(EpisodeKey(fDestTitle.AsString, fDestEpNum.AsString));
      Eps.Next;
    end;
    TEps.First;
    while not TEps.EOF do
    begin
      sTitle := fSrcTitle.AsString;
      if sTitle = '' then
      begin
        FFields.SetValue(dbTempEps, 'TITLE', AFallbackTitle);
        sTitle := fSrcTitle.AsString;
      end;
      // Compared as they are stored, so "Law &amp; Order" is found too.
      sTitle := DecodeHTMLEntities(sTitle);
      sEpNum := RemoveAllSpacesAndDots(DecodeHTMLEntities(fSrcEpNum.AsString));
      if not Keys.Contains(EpisodeKey(sTitle, sEpNum)) then
      begin
        try
          sEpName := DecodeHTMLEntities(fSrcEpName.AsString);
          Eps.Append;
          fDestTitle.AsString := sTitle;
          fDestEpNum.AsString := sEpNum;
          fDestEpName.AsString := sEpName;
          fDestSort.AsString := StripNonAlphaNum(sTitle + sEpNum + sEpName);
          Eps.Post;
          Keys.Add(EpisodeKey(sTitle, sEpNum));
          Inc(Result);
        except
          on E: Exception do
          begin
            if IsProgrammingError(E) then raise;
            Eps.Cancel;
            LogError(sb(['TEpisodeImport.CopyNew Error Appending: ',
              sTitle, ' ', sEpNum, ' ', sEpName, ' ', ' to EPS.DBF']), E);
          end;
        end;
      end;
      TEps.Next;
    end;
  finally
    // These aren't the guards'; EnableControls is.
    Eps.Filtered := WasFiltered;
    Eps.IndexName := OldIndex;
    Eps.ReadOnly := WasReadOnly;
  end;
end;

end.
