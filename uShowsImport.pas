{ Filey - uShowsImport.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uShowsImport

   Filling an empty SHOWS.DBF from epguides.com's allshows.txt, as TForm1.
   SyncShowsDatabase does at startup and after File > New Shows Database:
   DownloadAllShows fetches the list, TShowsImport parses its lines and
   appends a row for each show, and PrepareShowsTableForImport and
   FinishShowsTable set the table up for the bulk load and index it after.

   Nothing here touches the LCL: progress and Cancel go through
   TShowsImport's events, and the form keeps the Progress page, the status
   bar and SSL setup (which can ask the user). Tested in
   tests/tcShowsImport.pas.
============================================================================== }

unit uShowsImport;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db, dbf, uUtils, uRunEx;

const
  ALLSHOWS_URL = 'https://epguides.com/common/allshows.txt';

type
  TShowsImport = class;
  // Every few hundred rows appended: ALine of Sender.LineCount reached,
  // AAdded rows added so far.
  TShowsRowProgress = procedure(Sender: TShowsImport;
    ALine, AAdded: Integer) of object;

  // allshows.txt's lines, header first, made into SHOWS.DBF rows. Parse
  // runs on worker threads; AppendTo writes the rows on the calling
  // thread, since a .dbf has a single writer. DebugLog reports how long
  // each took.
  TShowsImport = class
  private
    FDirs: TStringArray;
    FKeys: TStringArray;
    FLines: TStrings;
    FOnParseProgress: TParallelProgress;
    FOnQueryCancel: TParallelCancelCheck;
    FOnRowProgress: TShowsRowProgress;
    FStartTime: TDateTime;
    FTitles: TStringArray;
    FUse: TBooleanArray;
    function Canceled: Boolean;
    function GetLineCount: Integer;
    procedure ParseJob(AIndex: Integer);

  public
    // ALines stays the caller's and must outlive the import.
    constructor Create(ALines: TStrings);
    // Appends the parsed rows to ADataSet's TITLE, DIRECTORY and
    // SEARCHTHIS. Returns rows added; stops early on Cancel.
    function AppendTo(ADataSet: TDataSet): Integer;
    // Splits every line into fields, decodes entities and builds the
    // search keys. False if cancelled.
    function Parse: Boolean;
    // Whether line ALine gives a row (after Parse), and the row it gives.
    function RowAt(ALine: Integer; out ATitle, ADir, AKey: String): Boolean;
    // Lines, the header included.
    property LineCount: Integer read GetLineCount;
    // Parse's progress, as its chunks of lines finish.
    property OnParseProgress: TParallelProgress read FOnParseProgress
      write FOnParseProgress;
    // True stops Parse (before chunks not yet started) and AppendTo.
    property OnQueryCancel: TParallelCancelCheck read FOnQueryCancel
      write FOnQueryCancel;
    property OnRowProgress: TShowsRowProgress read FOnRowProgress
      write FOnRowProgress;
    // When the import began (set by the caller; Create sets Now), for
    // OnRowProgress's elapsed time.
    property StartTime: TDateTime read FStartTime write FStartTime;
  end;

// SHOWS.DBF's SEARCHTHIS for one row: the Key of the title and of the
// epguides directory, each followed by '|', with one more '|' in front.
// The import and TForm1.RefreshShowsSearchKeys both build it here, so they
// can't drift apart.
function ShowsSearchKey(const ATitle, ADir: String): String;

// Fetches allshows.txt into AFileName, checking epguides.com's certificate.
// The SSL library must be loaded first. Raises on failure.
procedure DownloadAllShows(const AFileName: String);

// Empties aDB for the import and drops its TITLE index, which would
// otherwise check every row appended for uniqueness;
// FinishShowsTable rebuilds it once, at the end.
procedure PrepareShowsTableForImport(aDB: TDbf);

// After the import: packs aDB and indexes it on SORTKEY (which TAccessDbf
// filled in as each row was posted).
procedure FinishShowsTable(aDB: TDbf);

implementation

uses
  fphttpclient, Math, uBaseUtils, uDBF, uDBFManager, uHTTPTrust,
  uManagedUtils;

const
  // allshows.txt lines per ParseJob: enough that handing out a job costs
  // nothing next to doing it, few enough that the work spreads evenly over
  // the threads and the progress moves smoothly.
  IMPORT_PARSE_CHUNK = 500;
  // Rows appended between OnRowProgress calls.
  ROW_PROGRESS_BATCH = 250;

procedure DownloadAllShows(const AFileName: String);
var
  Client: TFPHTTPClient;
  RawText: TStringList;
begin
  RawText := TStringList.Create;
  // An instance rather than TFPHTTPClient.SimpleGet, which makes its own
  // client and so could not be told to check the certificate.
  Client := TFPHTTPClient.Create(nil);
  try
    SecureHTTPClient(Client);
    RawText.Text := Client.Get(ALLSHOWS_URL);
    RawText.SaveToFile(AFileName);
  finally
    Client.Free;
    RawText.Free;
  end;
end;

procedure FinishShowsTable(aDB: TDbf);
begin
  PackThisTable(aDB);
  AddIndexExclusive(aDB, SHOWS_ORDER_TAG, SHOWS_ORDER_FIELDS,
    [ixCaseInsensitive, ixunique]);
  aDB.IndexName := SHOWS_ORDER_TAG;
end;

procedure PrepareShowsTableForImport(aDB: TDbf);
begin
  ZapPackTable(aDB);
  // Zap and PackTable clear rows, not index files.
  DeleteIndexIfPresentExclusive(aDB, 'TITLE');
end;

function ShowsSearchKey(const ATitle, ADir: String): String;
begin
  Result := sb(['|', ATitle.Key, '|', ADir.Key, '|']);
end;

{ TShowsImport }

constructor TShowsImport.Create(ALines: TStrings);
begin
  inherited Create;
  FLines := ALines;
  FStartTime := Now;
end;

function TShowsImport.AppendTo(ADataSet: TDataSet): Integer;
var
  FldTitle, FldDir, FldSearch: TField; // looked up once, not per row
  iLine, iSinceReport: Integer;
  WriteStart: QWord;
begin
  Result := 0;
  WriteStart := GetTickCount64;
  FldTitle := ADataSet.FieldByName('TITLE');
  FldDir := ADataSet.FieldByName('DIRECTORY');
  FldSearch := ADataSet.FieldByName('SEARCHTHIS');
  iSinceReport := 0;
  for iLine := 1 to Length(FUse) - 1 do // line 0 is the header
  begin
    if Canceled then Break;
    if FUse[iLine] then
    begin
      ADataSet.Append;
      FldTitle.AsString := FTitles[iLine];
      FldDir.AsString := FDirs[iLine];
      FldSearch.AsString := FKeys[iLine];
      ADataSet.Post;
      Inc(Result);
      Inc(iSinceReport);
    end;
    if iSinceReport >= ROW_PROGRESS_BATCH then
    begin
      if Assigned(FOnRowProgress) then FOnRowProgress(Self, iLine + 1, Result);
      iSinceReport := 0;
    end;
  end;
  DebugLog(sb(['TShowsImport: appended ', Result, ' rows in ',
    GetTickCount64 - WriteStart, ' ms']));
end;

function TShowsImport.Canceled: Boolean;
begin
  Result := Assigned(FOnQueryCancel) and FOnQueryCancel();
end;

function TShowsImport.GetLineCount: Integer;
begin
  Result := FLines.Count;
end;

function TShowsImport.Parse: Boolean;
var
  iCount: Integer;
  ParseStart: QWord;
begin
  iCount := FLines.Count;
  FTitles := nil;
  FDirs := nil;
  FKeys := nil;
  FUse := nil;
  SetLength(FTitles, iCount);
  SetLength(FDirs, iCount);
  SetLength(FKeys, iCount);
  SetLength(FUse, iCount);
  if iCount > 1 then
  begin
    ParseStart := GetTickCount64;
    RunParallel((iCount - 1 + IMPORT_PARSE_CHUNK - 1) div IMPORT_PARSE_CHUNK,
      @ParseJob, ParallelThreadCount, FOnParseProgress, FOnQueryCancel);
    DebugLog(sb(['TShowsImport: parsed ', iCount - 1, ' lines in ',
      GetTickCount64 - ParseStart, ' ms']));
  end;
  Result := not Canceled;
end;

// One chunk of lines, parsed on a worker thread, with a TStringList of its
// own and writing only to its own lines' entries. DecodeHTMLEntities, Trim
// and ShowsSearchKey only work on the strings they're given.
procedure TShowsImport.ParseJob(AIndex: Integer);
var
  Fields: TStringList;
  iFirst, iLast, iLine: Integer;
  sLine, sTitle: String;
begin
  // Line 0 is the header.
  iFirst := 1 + AIndex * IMPORT_PARSE_CHUNK;
  iLast := Min(FLines.Count - 1, iFirst + IMPORT_PARSE_CHUNK - 1);
  Fields := TStringList.Create;
  try
    Fields.StrictDelimiter := True;
    Fields.Delimiter := ',';
    for iLine := iFirst to iLast do
    begin
      sLine := FLines[iLine];
      if not sLine.IsNotBlank then Continue;
      Fields.DelimitedText := sLine;
      if (Fields.Count < 3) or IsEmptyRecord(Fields) then Continue;
      sTitle := DecodeHTMLEntities(Fields[0].Trim).Replace(#10, '');
      FTitles[iLine] := sTitle;
      FDirs[iLine] := Fields[1].Trim;
      FKeys[iLine] := ShowsSearchKey(sTitle, FDirs[iLine]);
      FUse[iLine] := True;
    end;
  finally
    Fields.Free;
  end;
end;

function TShowsImport.RowAt(ALine: Integer; out ATitle, ADir,
  AKey: String): Boolean;
begin
  Result := (ALine >= 0) and (ALine < Length(FUse)) and FUse[ALine];
  if Result then
  begin
    ATitle := FTitles[ALine];
    ADir := FDirs[ALine];
    AKey := FKeys[ALine];
  end
  else
  begin
    ATitle := '';
    ADir := '';
    AKey := '';
  end;
end;

end.
