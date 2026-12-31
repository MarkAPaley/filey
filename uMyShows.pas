{ Filey - uMyShows.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uMyShows

   myshows.txt: the user's own shows, ones epguides.com's allshows.txt
   hasn't got. SHOWS.DBF can be thrown away and made again from the two.

   It has allshows.txt's columns (title, directory, ...), of which the first
   two are used, but is UTF-8. A person can edit it: it is read again each
   time, and lines this unit doesn't change are written back as they were.

   The form calls Put and Remove as shows are added, edited and deleted in
   the grid, and MergeInto at startup and once SHOWS.DBF is rebuilt. Tested
   in tests/tcMyShows.pas.
============================================================================== }

unit uMyShows;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, db;

const
  MYSHOWS_TXT = 'myshows.txt';

type
  TMyShows = class
  private
    FFileName: String;
    FLines: TStringList; // header first
    // The line with ATitle's show, or -1. Titles match when SHOWS.DBF
    // would sort them the same (ShowsSortKey), so whatever the case.
    function IndexOf(const ATitle: String): Integer;
    procedure Load;
    procedure Save;

  public
    constructor Create(const AFileName: String);
    function Has(const ATitle: String): Boolean;
    // Appends to ASet (SHOWS.DBF, unfiltered) each show whose title it
    // hasn't got. Returns how many. ASet must not be empty: a SHOWS.DBF
    // with only these in it would never get epguides' list.
    function MergeInto(ASet: TDataSet): Integer;
    // Adds a show; or, if AOldTitle is one here, changes it.
    procedure Put(const AOldTitle, ATitle, ADirectory: String);
    // Takes a show out, if it is here.
    procedure Remove(const ATitle: String);
    destructor Destroy; override;
    property FileName: String read FFileName;
  end;

implementation

uses
  Generics.Collections, LazUTF8, LConvEncoding, uDBF, uManagedUtils,
  uShowsImport, uSmart, uUtils;

const
  HEADER = 'title,directory,tvrage,TVmaze,start date,end date';
  BOM = #$EF#$BB#$BF;

type
  TTitleKeys = specialize THashSet<String>;

// A line's fields; a TITLE's entities decoded, as TShowsImport does.
function LineTitle(const ALine: String): String;
var
  Fields: TSmartStrings;
begin
  Result := '';
  Fields.Value.StrictDelimiter := True;
  Fields.Value.Delimiter := ',';
  Fields.Value.DelimitedText := ALine;
  if Fields.Value.Count > 0 then
    Result := Trim(DecodeHTMLEntities(Fields.Value[0]));
end;

function Quoted(const s: String): String;
begin
  Result := '"' + StringReplace(Trim(s), '"', '""', [rfReplaceAll]) + '"';
end;

{ TMyShows }

constructor TMyShows.Create(const AFileName: String);
begin
  inherited Create;
  FFileName := AFileName;
  FLines := TStringList.Create;
end;

function TMyShows.Has(const ATitle: String): Boolean;
begin
  Load;
  Result := IndexOf(ATitle) >= 0;
end;

function TMyShows.IndexOf(const ATitle: String): Integer;
var
  sKey: String;
begin
  sKey := ShowsSortKey(Trim(ATitle));
  if sKey <> '' then for Result := 1 to FLines.Count - 1 do
      if ShowsSortKey(LineTitle(FLines[Result])) = sKey then Exit;
  Result := -1;
end;

procedure TMyShows.Load;
var
  s: String;
begin
  FLines.Clear;
  if FileExists(FFileName) then FLines.LoadFromFile(FFileName);
  s := FLines.Text;
  if Copy(s, 1, Length(BOM)) = BOM then Delete(s, 1, Length(BOM));
  // Saved by an editor that doesn't do UTF-8.
  if FindInvalidUTF8Codepoint(PChar(s), Length(s)) >= 0 then
    s := CP1252ToUTF8(s);
  FLines.Text := s;
  // Without it the first show would be taken for the header.
  if (FLines.Count = 0) or not SameText(LineTitle(FLines[0]), 'title') then
    FLines.Insert(0, HEADER);
end;

function TMyShows.MergeInto(ASet: TDataSet): Integer;
var
  FldDir, FldSearch, FldTitle: TField;
  Import: TShowsImport;
  ImportOwner: specialize TOwned<TShowsImport>;
  Keys: TTitleKeys;
  KeysOwner: specialize TOwned<TTitleKeys>;
  i: Integer;
  sDir, sKey, sTitle: String;
begin
  Result := 0;
  Load;
  // TShowsImport wants three fields; a line typed by hand may stop sooner.
  for i := 1 to FLines.Count - 1 do if Trim(FLines[i]) <> '' then
      FLines[i] := FLines[i] + ',,';
  if (FLines.Count < 2) or ASet.IsEmpty then Exit;
  Import := ImportOwner.Own(TShowsImport.Create(FLines));
  if not Import.Parse then Exit;
  FldTitle := ASet.FieldByName('TITLE');
  FldDir := ASet.FieldByName('DIRECTORY');
  FldSearch := ASet.FieldByName('SEARCHTHIS');
  Keys := KeysOwner.Own(TTitleKeys.Create);
  ASet.First;
  while not ASet.EOF do
  begin
    Keys.Add(ShowsSortKey(TrimRight(FldTitle.AsString)));
    ASet.Next;
  end;
  for i := 1 to FLines.Count - 1 do
  begin
    if not Import.RowAt(i, sTitle, sDir, sKey) or (sTitle = '') then Continue;
    // Add is False when it is there already, from epguides or from here.
    if not Keys.Add(ShowsSortKey(sTitle)) then Continue;
    ASet.Append;
    FldTitle.AsString := sTitle;
    FldDir.AsString := sDir;
    FldSearch.AsString := sKey;
    ASet.Post;
    Inc(Result);
  end;
end;

procedure TMyShows.Put(const AOldTitle, ATitle, ADirectory: String);
var
  i: Integer;
  sLine: String;
begin
  if Trim(ATitle) = '' then Exit;
  Load;
  i := IndexOf(AOldTitle);
  if i < 0 then i := IndexOf(ATitle);
  sLine := Quoted(ATitle) + ',' + Quoted(ADirectory) + ',,,,';
  if i < 0 then FLines.Add(sLine)
  else if FLines[i] = sLine then Exit
  else
    FLines[i] := sLine;
  Save;
end;

procedure TMyShows.Remove(const ATitle: String);
var
  i: Integer;
begin
  Load;
  i := IndexOf(ATitle);
  if i < 0 then Exit;
  // Every line with it, should it be there twice.
  while i >= 0 do
  begin
    FLines.Delete(i);
    i := IndexOf(ATitle);
  end;
  Save;
end;

procedure TMyShows.Save;
begin
  FLines.SaveToFile(FFileName);
end;

destructor TMyShows.Destroy;
begin
  FLines.Free;
  inherited Destroy;
end;

end.
