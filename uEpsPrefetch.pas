{ Filey - uEpsPrefetch.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uEpsPrefetch

   Episode-list pages fetched ahead, for a lookup across several shows.

   TForm1.actLookupEpsExecute looks episodes up one file at a time, and the
   first file of each show (not already looked up today) waits while
   DownLoadEps fetches that show's epguides page. With several shows in one
   batch, Start begins all their pages downloading at once, in the
   background (uBrowser's download threads), before the lookup begins;
   ParseHTMLToMemo then takes each page from here (Take) instead of
   fetching it itself. With just one show there's nothing to overlap, so
   nothing is fetched ahead and nothing changes.

   The shows are only guessed here - an exact match of the title parsed
   from each file name, the first step PerformTitleLookup tries. A file
   whose show takes more than that (episode name, year, folder name, or
   asking) still gets its page the usual way when it comes to it; a page
   fetched for a wrong guess is simply never used. No table is touched
   from a background thread: the downloads only fill memory.

   These were TForm1.StartEpsPrefetch, StopEpsPrefetch and
   TakePrefetchedEpsPage. The form keeps the internet check, the SSL setup
   (OnPrepare) and its shutting-down flag (OnStopping). LIST.DBF and
   SHOWS.DBF stay the form's: TEpsPrefetch reads the table array it is
   given. Tested in tests/tcEpsPrefetch.pas.
============================================================================== }

unit uEpsPrefetch;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, uBrowser, uDBF, uTableFields;

type
  TEpsPrefetchQuery = function: Boolean of object;

  TEpsPrefetch = class
  private
    FBatch: TBrowserDownloadBatch;
    FFields: TTableFields;
    FOnPrepare: TEpsPrefetchQuery;
    FOnStopping: TEpsPrefetchQuery;
    FTables: PDBFArray;
    // The batch's addresses, at the same indexes as its downloads.
    FURLs: TStringList;
    function Stopping: Boolean;

  public
    // ATables: the form's tables, read on every call; AFields reads their
    // fields.
    constructor Create(ATables: PDBFArray; AFields: TTableFields);
    // The pages Start would fetch: one for each show guessed for LIST's
    // video files without a new name yet, not looked up on AToday, as
    // DownLoadEps asks for them (ABaseURL + folder + '/'). Empty with
    // fewer than two (uEpisodeMatching.TEpsPagePlan). SHOWS.DBF's filter
    // is put back; both tables are left on their last row, as the lookup
    // that follows moves them itself. The caller frees the list.
    function PagesToFetch(const AToday, ABaseURL: String): TStringList;
    // Stops any earlier batch, then starts PagesToFetch's pages
    // downloading, up to four at a time - unless there are none, the
    // download threads aren't available, or OnPrepare says no.
    procedure Start(const AToday, ABaseURL: String);
    // Stops any downloads still under way and lets the batch go. A download
    // thread still finishing a request holds its own reference, so the
    // batch outlives this until that thread is done.
    procedure Stop;
    // AURL's page if Start fetched it, waiting (window responsive) up to
    // 30 seconds for it if it's still on its way. False if it wasn't
    // fetched ahead, or failed - the caller then fetches it itself.
    // AContent gets the page's bytes exactly as TFPHTTPClient.Get would
    // return them.
    function Take(const AURL: String; out AContent: String): Boolean;
    destructor Destroy; override;
    // Called just before the downloads start: False (the SSL library
    // couldn't be set up) starts none. Unset: they start.
    property OnPrepare: TEpsPrefetchQuery read FOnPrepare write FOnPrepare;
    // True once filey is closing: the scan and the wait stop. Unset: never.
    property OnStopping: TEpsPrefetchQuery read FOnStopping write FOnStopping;
  end;

implementation

uses
  db, dbf, Forms, Math, uEpisodeMatching, uManagedUtils, uUtils;

constructor TEpsPrefetch.Create(ATables: PDBFArray; AFields: TTableFields);
begin
  inherited Create;
  FTables := ATables;
  FFields := AFields;
end;

function TEpsPrefetch.PagesToFetch(const AToday, ABaseURL: String):
  TStringList;
var
  Keys: TStringList;
  Plan: TEpsPagePlan;

  // The distinct title keys still to be looked up: LIST's video files
  // without a new name yet.
  procedure CollectTitleKeys;
  var
    Tbl: TDbf;
    Guard: TDataLayoutGuard;
    sKey: String;
  begin
    Tbl := FTables^[dbList].aDB;
    if not (Assigned(Tbl) and Tbl.Active) then Exit;
    Guard := TDataLayoutGuard.Create(Tbl);
    Tbl.First;
    while not Tbl.EOF do
    begin
      if (FFields.ListTreeLevel = '0') and FFields.ListTo.IsEmpty then
      begin
        sKey := FFields.ListTitle.Key;
        if sKey.IsNotEmpty then Keys.Add(sKey);
      end;
      Tbl.Next;
    end;
  end;

  // One pass over SHOWS.DBF, every show handed to Plan. SHOWS' filter is
  // put back afterwards (not its position: TDataLayoutGuard only holds its
  // grid still).
  procedure ScanShows;
  var
    bWasFiltered: Boolean;
    Tbl: TDbf;
    FldDate, FldDir, FldSearch: TField;
    Guard: TDataLayoutGuard;
    OldOnFilter: TFilterRecordEvent;
  begin
    Tbl := FTables^[dbShows].aDB;
    if not (Assigned(Tbl) and Tbl.Active) then Exit;
    Guard := TDataLayoutGuard.Create(Tbl);
    bWasFiltered := Tbl.Filtered;
    OldOnFilter := Tbl.OnFilterRecord;
    try
      Tbl.Filtered := False;
      FldSearch := Tbl.FieldByName('SEARCHTHIS');
      FldDir := Tbl.FieldByName('DIRECTORY');
      FldDate := Tbl.FieldByName('LOOKUPDATE');
      Tbl.First;
      while not Tbl.EOF do
      begin
        if Stopping then Exit;
        Plan.AddShow(FldSearch.AsString, FldDir.AsString, FldDate.AsString);
        Tbl.Next;
      end;
    finally
      Tbl.OnFilterRecord := OldOnFilter;
      Tbl.Filtered := bWasFiltered;
      // Its record count, with the filter off and on again.
      FTables^[dbShows].aRecCountDirty := True;
    end;
  end;

begin
  Keys := TStringList.Create;
  Plan := nil;
  try
    Keys.Sorted := True;
    Keys.Duplicates := dupIgnore;
    Keys.CaseSensitive := True;
    CollectTitleKeys;
    // One show (the usual case): nothing to overlap.
    if (Keys.Count < 2) or Stopping then Exit(TStringList.Create);
    Plan := TEpsPagePlan.Create(Keys);
    ScanShows;
    if Stopping then Exit(TStringList.Create);
    Result := Plan.PagesToFetch(AToday, ABaseURL);
  finally
    Keys.Free;
    Plan.Free;
  end;
end;

procedure TEpsPrefetch.Start(const AToday, ABaseURL: String);
var
  URLs: TStringList;
begin
  Stop;
  if Stopping or not BrowserThreadsAvailable then Exit;
  URLs := PagesToFetch(AToday, ABaseURL);
  try
    if (URLs.Count = 0) or Stopping then Exit;
    if Assigned(FOnPrepare) and not FOnPrepare() then Exit;
    DebugLog(sb(['TEpsPrefetch.Start: fetching ', URLs.Count,
      ' episode pages ahead: ', URLs.CommaText]));
    FBatch := TBrowserDownloadBatch.Create(URLs, True);
    FURLs := URLs;
    URLs := nil; // FURLs owns it now
    StartBrowserDownloads(FBatch, Min(4, FURLs.Count));
  finally
    URLs.Free;
  end;
end;

procedure TEpsPrefetch.Stop;
begin
  if Assigned(FBatch) then
  begin
    FBatch.Cancel;
    FBatch.Release;
    FBatch := nil;
  end;
  FreeAndNil(FURLs);
end;

function TEpsPrefetch.Stopping: Boolean;
begin
  Result := Assigned(FOnStopping) and FOnStopping();
end;

function TEpsPrefetch.Take(const AURL: String; out AContent: String): Boolean;
const
  WAIT_MAX_MS = 30000;
var
  i: Integer;
  Item: TBrowserDownload;
  StartTick: QWord;
begin
  Result := False;
  AContent := '';
  if not (Assigned(FBatch) and Assigned(FURLs)) then Exit;
  i := FURLs.IndexOf(AURL);
  if i < 0 then Exit;
  StartTick := GetTickCount64;
  while (FBatch.Finished(i) = nil) and not FBatch.AllDone do
  begin
    if Stopping or (GetTickCount64 - StartTick >= WAIT_MAX_MS) then Exit;
    Application.ProcessMessages;
    Sleep(10);
  end;
  Item := FBatch.Finished(i);
  if not (Assigned(Item) and Item.OK) then
  begin
    if Assigned(Item) then
      DebugLog(sb(['TEpsPrefetch.Take: ', AURL, ' failed (',
        Item.ErrorText, '); fetching it again']));
    Exit;
  end;
  SetLength(AContent, Length(Item.Data));
  if Length(Item.Data) > 0 then
    Move(Item.Data[1], AContent[1], Length(Item.Data));
  DebugLog(sb(['TEpsPrefetch.Take: ', AURL, ' (', Length(AContent),
    ' bytes, fetched ahead)']));
  Result := True;
end;

destructor TEpsPrefetch.Destroy;
begin
  Stop;
  inherited Destroy;
end;

end.
