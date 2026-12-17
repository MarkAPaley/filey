{ Filey - uEpisodeImport.pas

Copyright (C) 2026 Mark A Paley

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
    // were added.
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
  Variants, uDBFManager, uManagedUtils, uUtils;

constructor TEpisodeImport.Create(ATables: PDBFArray; AFields: TTableFields;
  AMatcher: TEpisodeMatcher);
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
  EpIsFound: Boolean;
  EPS, TEps: TDbf;
  EpsGuard, TempEpsGuard: TDataLayoutGuard;
  fDestTitle, fDestEpNum, fDestEpName, fDestSort: TField;
  fSrcTitle, fSrcEpNum, fSrcEpName: TField;
  OldIndex, sEpName, sEpNum, sTitle: String;
  WasReadOnly: Boolean;
begin
  Result := 0;
  TEps := FTables^[dbTempEps].aDB;
  EPS := FTables^[dbEps].aDB;
  TEps.Active := True;
  EPS.Active := True;
  EpsGuard := TDataLayoutGuard.Create(EPS);
  TempEpsGuard := TDataLayoutGuard.Create(TEps);
  fSrcTitle := TEps.FieldByName('TITLE');
  fSrcEpNum := TEps.FieldByName('EPNUM');
  fSrcEpName := TEps.FieldByName('EPNAME');
  fDestTitle := EPS.FieldByName('TITLE');
  fDestEpNum := EPS.FieldByName('EPNUM');
  fDestEpName := EPS.FieldByName('EPNAME');
  fDestSort := EPS.FieldByName('SORTORDER');
  OldIndex := EPS.IndexName;
  EPS.IndexName := 'SORTORDER';
  WasReadOnly := EPS.ReadOnly;
  EPS.ReadOnly := False;
  try
    TEps.First;
    while not TEps.EOF do
    begin
      sTitle := fSrcTitle.AsString;
      if sTitle = '' then
      begin
        FFields.SetValue(dbTempEps, 'TITLE', AFallbackTitle);
        sTitle := fSrcTitle.AsString;
      end;
      sEpNum := fSrcEpNum.AsString;
      EpIsFound := EPS.Locate('TITLE;EPNUM', VarArrayOf([sTitle, sEpNum]),
        [loCaseInsensitive]);
      if not EpIsFound then
      begin
        try
          sTitle := DecodeHTMLEntities(sTitle);
          sEpNum := RemoveAllSpacesAndDots(DecodeHTMLEntities(sEpNum));
          sEpName := DecodeHTMLEntities(fSrcEpName.AsString);
          EPS.Append;
          fDestTitle.AsString := sTitle;
          fDestEpNum.AsString := sEpNum;
          fDestEpName.AsString := sEpName;
          fDestSort.AsString := StripNonAlphaNum(sTitle + sEpNum + sEpName);
          EPS.Post;
          Inc(Result);
        except
          on E: Exception do
          begin
            if IsProgrammingError(E) then raise;
            EPS.Cancel;
            LogError(sb(['TEpisodeImport.CopyNew Error Appending: ',
              sTitle, ' ', sEpNum, ' ', sEpName, ' ', ' to EPS.DBF']), E);
          end;
        end;
      end;
      TEps.Next;
    end;
  finally
    // Index and ReadOnly aren't the guards'; EnableControls is.
    EPS.IndexName := OldIndex;
    EPS.ReadOnly := WasReadOnly;
  end;
end;

end.
