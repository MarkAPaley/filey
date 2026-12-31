{ Filey - uEpGuideScraping.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uEpGuideScraping

   Pulls the show title and the episode list out of a downloaded EpGuides
   show page. A different concern from uEpisodeMatching, which recognises
   episodes in video *file names*.

   Extracted from TForm1: HackFrom/HackTo were TForm1 methods, and the scrape
   loop was the middle of TForm1.ParseHTMLToMemo. Nothing here touches a
   TDbf, a memo or any other UI state, and nothing fetches: the caller
   downloads the page, passes its HTML in, and does what it likes with the
   rows that come back (ParseHTMLToMemo formats each episode number with
   TEpisodeMatcher.FormatEpStr and writes the rows to dbTempEps and Memo1).
============================================================================== }

unit uEpGuideScraping;

{$mode objfpc}
{$LONGSTRINGS ON}
{$H+}

interface

type
  // One episode row from an EpGuides page. EpNum is the raw text of the
  // episode-number cell (e.g. '1-1', with any &nbsp; removed), not yet
  // passed through TEpisodeMatcher.FormatEpStr.
  TEpGuideRow = record
    EpNum: String;
    EpName: String;
  end;
  TEpGuideRows = array of TEpGuideRow;

// Sloppy routines to scrape info out of web pages. Both look for sFind in s;
// if it isn't there they return '' and change nothing. Otherwise sRight and s
// become everything after sFind, and:
//   HackFrom appends everything up to and including sFind's first character
//            to sLeft (it does not reset it), and returns the new s;
//   HackTo   sets sLeft to everything before sFind, with every &nbsp;
//            removed, and returns that.
function HackFrom(const sFind: String; var s, sLeft, sRight: String): String;
function HackTo(const sFind: String; var s, sLeft, sRight: String): String;

// Scrapes an EpGuides show page. AHasTitle is True if the page's title
// heading was found, and ATitle is then that title ('' otherwise). Episode
// rows are scraped whether or not the title was found.
function ParseEpGuidesPage(const AHtml: String; out ATitle: String;
  out AHasTitle: Boolean): TEpGuideRows;

implementation

uses
  LazUTF8, StrUtils, uUtils;

const
  LE = LineEnding;

function HackFrom(const sFind: String; var s, sLeft, sRight: String): String;
var
  k: Integer = 0;
begin
  k := UTF8Pos(sFind, s);
  if k = 0 then Result := ''
  else
  begin
    sRight := UTF8Copy(s, k + UTF8Length(sFind), MaxInt);
    sLeft := sLeft + UTF8Copy(s, 1, k);
    s := sRight;
    Result := s;
  end;
end;

function HackTo(const sFind: String; var s, sLeft, sRight: String): String;
var
  k: Integer = 0;
begin
  k := UTF8Pos(sFind, s);
  if k = 0 then Result := ''
  else
  begin
    sRight := UTF8Copy(s, k + UTF8Length(sFind), MaxInt);
    sLeft := UTF8Copy(s, 1, k - 1);
    sLeft := ReplaceStr(sLeft, '&nbsp;', '');
    s := sRight;
    Result := sLeft;
  end;
end;

function ParseEpGuidesPage(const AHtml: String; out ATitle: String;
  out AHasTitle: Boolean): TEpGuideRows;
const sDigit = ['0'..'9'];
var
  IsDone: Boolean = False;
  n: Integer = 0;
  s, sLeft, sRight: String;

// sDigit is a set of AnsiChar, and s[1] below is raw byte indexing, not
// codepoint indexing - deliberately, not by accident. This is safe for
// UTF-8: ASCII bytes 0x30-0x39 ('0'..'9') can never occur as part of a
// multi-byte UTF-8 sequence (continuation bytes are always 0x80-0xBF, lead
// bytes always >=0xC0), and index 1 is always a genuine character boundary.
// Contrast with HackFrom/HackTo above, which use UTF8Pos/UTF8Copy because
// they search for and slice out arbitrary substrings, not a single known
// ASCII character.
  procedure SkipEmptyRow;
  begin
    // Guards s[1] explicitly rather than relying on the fact that
    // HackFrom's "Result := s" coupling currently guarantees s is
    // non-empty whenever IsDone is False (see HackFrom above) - that
    // invariant lives in a different function and shouldn't have to be
    // re-derived just to trust this line.
    if (s <> '') and not (s[1] in sDigit) then repeat
        s := sRight;
        IsDone := (HackFrom('epinfo left pad''>', s, sLeft, sRight) = '');
      until IsDone or (s = '') or (s[1] in sDigit);
  end;

begin
  Result := nil;
  ATitle := '';
  AHasTitle := False;
  s := AHtml;
  sLeft := '';
  sRight := '';
  // this crazyness weeds out html pages which don't conform to what's expected
  IsDone := (HackFrom('<a href="http://www.imdb.com/title/',
    s, sLeft, sRight) = '');
  //IsDone := (HackFrom('>Titles</th>', s, sLeft, sRight) = '');
  if not IsDone then
  begin
    s := sRight;
    IsDone := (HackTo('>', s, sLeft, sRight) = '');
  end;
  if not IsDone then
  begin
    s := sRight;
    IsDone := (HackTo('</a></h2>', s, sLeft, sRight) = '');
  end;
  if not IsDone then
  begin
    s := sRight;
    ATitle := sLeft;
    AHasTitle := True;
  end;
  IsDone := (HackFrom('epinfo left pad''>', s, sLeft, sRight) = '');

  while not IsDone do
  begin
    SkipEmptyRow;
    if IsDebugBuild then
      DebugLog(sb(['sLeft= ', SafeCopy(sLeft, 1, 50), LE, LE,
        'sRight= ', SafeCopy(sRight, 1, 50), LE, LE, 's=',
        SafeCopy(s, 1, 50)]));
    SetLength(Result, n + 1);
    Result[n].EpNum := HackTo('</td>', s, sLeft, sRight);
    HackFrom('href=', s, sLeft, sRight);
    HackTo('>', s, sLeft, sRight);
    Result[n].EpName := HackTo('</a>', s, sLeft, sRight);
    Inc(n);
    IsDone := (HackFrom('epinfo left pad''>', s, sLeft, sRight) = '');
  end;
end;

end.
