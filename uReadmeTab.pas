{ Filey - uReadmeTab.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uReadmeTab

   The Readme tab: README.html in a THtmlViewer, links between the documents
   FILEY-SRC.ZIP carries (README_DOCS) opening in the same viewer, and a
   Back button that returns to the previous document where the reader left
   it. README2.html is too big for THtmlViewer, so links to it open the
   extracted copy in the default browser (README_EXTERNAL_DOCS).

   TReadmeTab is handed the tab's controls, which stay on TForm1
   (uMain.lfm). Reading a document out of FILEY-SRC.ZIP (OnLoadDoc) and
   opening one outside Filey (OnOpenExternally) stay on TForm1 too: the
   Privacy tab and the resource extraction share them.

   A document can have translations beside it in the zip, named by
   LocalizedDocName (Privacy_Policy.de.html); TForm1.LoadBundledDoc shows
   the one for the current language when there is one, English otherwise.

   BundledDocForLink, which decides which links are ours, and
   LocalizedDocName need no window and are tested in
   tests/tcReadmeLinks.pas.
============================================================================== }

unit uReadmeTab;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Buttons, ComCtrls, Controls, Graphics, HtmlGlobals,
  uManagedUtils;

const
  // Where Filey's documents live online. README links there, so that it
  // reads right on GitHub too; inside Filey, BundledDocForLink turns those
  // links into the copies this build carries.
  FILEY_REPO_URL = 'https://github.com/MarkAPaley/filey/';
  // The documents in FILEY-SRC.ZIP that the Readme tab shows, the first
  // being the one it opens on. Casing matters on Linux: these are the
  // names inside the zip.
  README_DOCS: array[0..1] of String =
    ('README.html', 'Privacy_Policy.html');
  // Documents in FILEY-SRC.ZIP that are far too big for THtmlViewer, so
  // links to them open the extracted copy in the default browser instead
  // (TForm1.OpenBundledDocExternally). README2.html embeds ~60 MB of
  // instructional GIFs so that it stays portable; in THtmlViewer it took
  // about a minute to load, with the UI frozen, and peaked at ~770 MB.
  README_EXTERNAL_DOCS: array[0..0] of String = ('README2.html');

type
  // Shows ADoc, as FILEY-SRC.ZIP carries it, in AViewer. False, with
  // AViewer left as it was, if the zip doesn't have ADoc.
  TLoadBundledDocEvent = function(constref AViewer: TSmartHtmlViewer;
    const ADoc: String): Boolean of object;
  // Opens ADoc (a README_EXTERNAL_DOCS name) outside Filey, or failing
  // that AFallbackURL.
  TOpenDocExternallyEvent = procedure(const ADoc, AFallbackURL: String) of
    object;
  // True once the program has started closing.
  TReadmeQueryEvent = function: Boolean of object;

  TReadmeTab = class(TComponent)
  private
    FBackButton: TBitBtn;
    FBackGlyph: TBitmap;
    FBesideButton: TControl;
    FContainer: TWinControl;
    // The documents visited, oldest first, as "Name=Position"; the last one
    // is the one showing, and Back returns to the one before it, scrolled
    // to where the reader left it.
    FHistory: TSmartStrings;
    FOnLoadDoc: TLoadBundledDocEvent;
    FOnOpenExternally: TOpenDocExternallyEvent;
    FOnQueryShuttingDown: TReadmeQueryEvent;
    // The link LinkClick queued for DeferredLink.
    FPendingLink: String;
    FToolBar: TToolBar;
    FViewer: TSmartHtmlViewer;
    procedure BackClick(Sender: TObject);
    procedure DeferredLink(Data: PtrInt);
    procedure LinkClick(Sender: TObject; const SRC: ThtString;
      var Handled: Boolean);
    procedure SetupBackButton;
    function ShowDoc(const ADoc: String; APosition: Integer;
      const AAnchor: String = ''): Boolean;
    function ShuttingDown: Boolean;
    procedure UpdateBackButton;

  public
    // AContainer is where the viewer goes. The Back button is made on first
    // Show, in AToolBar beside ABesideButton, with ABackGlyph (the Browser
    // tab's Back arrow) so the two look alike. All of them are TForm1's and
    // outlive this (AOwner is the form).
    constructor Create(AOwner: TComponent; AContainer: TWinControl;
      AToolBar: TToolBar; ABesideButton: TControl; ABackGlyph: TBitmap);
      reintroduce;
    // The tab's OnHide: remembers where the reader was, so Show reopens the
    // same document there (and Back keeps working), and empties the viewer.
    procedure Hide;
    // The tab's OnShow: sets the viewer up and shows the document the
    // reader was on last, README_DOCS[0] the first time.
    procedure Show;
    // Puts the Back button's texts in the current language, and shows the
    // document on show again, in its translation if it has one.
    procedure TranslateTexts;
    // Drops any DeferredLink still queued: Application would otherwise call
    // it on a freed object. (TForm1.FormDestroy's RemoveAsyncCalls only
    // catches the form's own.)
    destructor Destroy; override;
    property OnLoadDoc: TLoadBundledDocEvent read FOnLoadDoc write FOnLoadDoc;
    property OnOpenExternally: TOpenDocExternallyEvent
      read FOnOpenExternally write FOnOpenExternally;
    property OnQueryShuttingDown: TReadmeQueryEvent
      read FOnQueryShuttingDown write FOnQueryShuttingDown;
  end;

// The README_DOCS or README_EXTERNAL_DOCS name of the document ALink points
// at, or '' if it isn't one of them. ALink may be relative
// ("README2.html"), a file:// URL, or an address in Filey's GitHub
// repository (FILEY_REPO_URL) - where GitHub shows the Markdown original,
// so "README2.md" there means README2.html here. Any other site's
// README.html is that site's business, so is left alone. AAnchor gets the
// "#name" part, if any, without the "#".
function BundledDocForLink(const ALink: String; out AAnchor: String): String;

// The name of ADoc's translation into language ALanguage (a uLanguage
// code): the code goes before the extension, so Privacy_Policy.html in
// German is Privacy_Policy.de.html, and in Brazilian Portuguese
// Privacy_Policy.pt_BR.html. English is the documents' own language, so
// for 'en' (or '') this is ADoc itself. Whether that translation exists
// is for the caller to find out; English is the fallback.
function LocalizedDocName(const ADoc, ALanguage: String): String;

// AHtml with each decimal <ol>'s numbers written into its items
// ("1.&nbsp;...") and the list's own marker turned off
// (list-style-type:none on each <li>). For THtmlViewer outside Windows:
// it draws an <ol>'s numbers with Canvas.TextOut after
// SetTextAlign(TA_BASELINE), an alignment that only its own HtmlMisc
// TextOut emulates there - so each number lands about a line below its
// item. Lists numbered with letters or Roman numerals (type="a", "i"...)
// and <ul> lists are left alone; <ol start="n"> is honoured.
function NumberOrderedLists(const AHtml: String): String;

implementation

uses
  Forms, LazUTF8, LCLIntf, StrUtils, uStrings, uUtils;

function BundledDocForLink(const ALink: String; out AAnchor: String): String;
var
  iPos: Integer;
  sDoc, sLink, sName: String;
begin
  Result := '';
  AAnchor := '';
  sLink := Trim(ALink);
  iPos := Pos('#', sLink);
  if iPos > 0 then
  begin
    AAnchor := Copy(sLink, iPos + 1, MaxInt);
    SetLength(sLink, iPos - 1);
  end;
  iPos := Pos('?', sLink);
  if iPos > 0 then SetLength(sLink, iPos - 1);
  // A bare "#name" is a place in the page on show: THtmlViewer's own job.
  if sLink = '' then Exit;
  // A scheme ("https:", "mailto:") - but not a drive letter ("C:").
  iPos := Pos(':', sLink);
  if (iPos > 2) and not sLink.StartsWith('file:', True) and
    not sLink.StartsWith(FILEY_REPO_URL, True) then Exit;
  // The last path segment. '/' and '\' are single bytes that never occur
  // inside a UTF-8 multi-byte sequence, so a byte search is Unicode-safe.
  sName := Copy(sLink, LastDelimiter('/\', sLink) + 1, MaxInt);
  if UTF8CompareText(ExtractFileExt(sName), '.md') = 0 then
    sName := ChangeFileExt(sName, '.html');
  for sDoc in README_DOCS do if UTF8CompareText(sDoc, sName) = 0 then
      Exit(sDoc);
  for sDoc in README_EXTERNAL_DOCS do if UTF8CompareText(sDoc, sName) = 0 then
      Exit(sDoc);
end;

function LocalizedDocName(const ADoc, ALanguage: String): String;
begin
  if (ALanguage = '') or SameText(ALanguage, 'en') then Exit(ADoc);
  Result := ChangeFileExt(ADoc, '') + '.' + ALanguage + ExtractFileExt(ADoc);
end;

// The value of attribute AName in tag ATag ('<ol type="1">'), or '' if
// the tag hasn't one. Quoted or bare; the name's case is ignored.
function TagAttribute(const ATag, AName: String): String;
var
  iPos, iEnd: Integer;
  cQuote: char;
  sLower: String;
begin
  Result := '';
  sLower := LowerCase(ATag);
  iPos := Pos(' ' + LowerCase(AName) + '=', sLower);
  if iPos = 0 then Exit;
  Inc(iPos, Length(AName) + 2);
  if iPos > Length(ATag) then Exit;
  if ATag[iPos] in ['"', ''''] then
  begin
    cQuote := ATag[iPos];
    iEnd := PosEx(cQuote, ATag, iPos + 1);
    if iEnd = 0 then Exit;
    Result := Copy(ATag, iPos + 1, iEnd - iPos - 1);
  end
  else
  begin
    iEnd := iPos;
    while (iEnd <= Length(ATag)) and not (ATag[iEnd] in [' ', '>', '/']) do
      Inc(iEnd);
    Result := Copy(ATag, iPos, iEnd - iPos);
  end;
end;

function NumberOrderedLists(const AHtml: String): String;
const
  NO_MARKER = 'list-style-type:none';
var
  // The next number of each open list, innermost last; 0 for one this
  // leaves alone (a <ul>, or an <ol> of letters or Roman numerals).
  Stack: array of Integer = nil;
  iEnd, iLast, iPos, iTop, iStyle: Integer;
  sName, sTag, sType: String;
begin
  Result := '';
  iLast := 1;
  iPos := Pos('<', AHtml);
  while iPos > 0 do
  begin
    iEnd := PosEx('>', AHtml, iPos);
    if iEnd = 0 then Break;
    sTag := Copy(AHtml, iPos, iEnd - iPos + 1);
    // The tag's name: '<li class=x>' -> 'li', '</ol>' -> '/ol'.
    sName := LowerCase(ExtractWord(1, Copy(sTag, 2, Length(sTag) - 2),
      [' ', #9, #10, #13, '/']));
    if (Length(sTag) > 1) and (sTag[2] = '/') then sName := '/' + sName;
    iTop := High(Stack);
    if sName = 'ol' then
    begin
      sType := TagAttribute(sTag, 'type');
      SetLength(Stack, Length(Stack) + 1);
      if (sType = '') or (sType = '1') then
        Stack[High(Stack)] := StrToIntDef(TagAttribute(sTag, 'start'), 1)
      else
        Stack[High(Stack)] := 0;
    end
    else if sName = 'ul' then
    begin
      SetLength(Stack, Length(Stack) + 1);
      Stack[High(Stack)] := 0;
    end
    else if ((sName = '/ol') or (sName = '/ul')) and (iTop >= 0) then
      SetLength(Stack, iTop)
    else if (sName = 'li') and (iTop >= 0) and (Stack[iTop] > 0) then
    begin
      // The marker off, in the item's own style if it has one.
      iStyle := Pos(' style="', LowerCase(sTag));
      if iStyle > 0 then Insert(NO_MARKER + ';', sTag, iStyle +
          Length(' style="'))
      else if sTag.EndsWith('/>') then
        Insert(' style="' + NO_MARKER + '"', sTag, Length(sTag) - 1)
      else
        Insert(' style="' + NO_MARKER + '"', sTag, Length(sTag));
      Result := Result + Copy(AHtml, iLast, iPos - iLast) +
        sTag + IntToStr(Stack[iTop]) + '.&nbsp;';
      Inc(Stack[iTop]);
      iLast := iEnd + 1;
    end;
    iPos := PosEx('<', AHtml, iEnd + 1);
  end;
  Result := Result + Copy(AHtml, iLast, MaxInt);
end;

constructor TReadmeTab.Create(AOwner: TComponent;
  AContainer: TWinControl; AToolBar: TToolBar; ABesideButton: TControl;
  ABackGlyph: TBitmap);
begin
  inherited Create(AOwner);
  FContainer := AContainer;
  FToolBar := AToolBar;
  FBesideButton := ABesideButton;
  FBackGlyph := ABackGlyph;
end;

// Back: to the document before this one, where the reader left it.
procedure TReadmeTab.BackClick(Sender: TObject);
var
  iLast: Integer;
begin
  iLast := FHistory.Value.Count - 1;
  if iLast < 1 then Exit;
  if ShowDoc(FHistory.Value.Names[iLast - 1],
    StrToIntDef(FHistory.Value.ValueFromIndex[iLast - 1], 0)) then
    FHistory.Value.Delete(iLast);
  UpdateBackButton;
end;

// Opens FPendingLink, queued by LinkClick: in the viewer, added to FHistory
// for Back, or - for README_EXTERNAL_DOCS - outside Filey.
procedure TReadmeTab.DeferredLink(Data: PtrInt);
var
  iLast: Integer;
  sAnchor: String = '';
  sDoc, sLink: String;
begin
  sLink := FPendingLink;
  FPendingLink := '';
  if sLink.IsEmpty or ShuttingDown or not Assigned(FViewer.Value) then Exit;
  sDoc := BundledDocForLink(sLink, sAnchor);
  if sDoc.IsEmpty then Exit;
  if IndexStr(sDoc, README_EXTERNAL_DOCS) >= 0 then
  begin
    if Assigned(FOnOpenExternally) then FOnOpenExternally(sDoc, sLink);
    Exit;
  end;
  iLast := FHistory.Value.Count - 1;
  // A link into the document already showing only scrolls.
  if (iLast >= 0) and (FHistory.Value.Names[iLast] = sDoc) then
  begin
    if not sAnchor.IsEmpty then FViewer.Value.PositionTo(UTF8Decode(sAnchor));
    Exit;
  end;
  // Where the reader was, for Back to return to.
  if iLast >= 0 then FHistory.Value.ValueFromIndex[iLast] :=
      IntToStr(FViewer.Value.Position);
  if ShowDoc(sDoc, 0, sAnchor) then FHistory.Value.Add(sDoc + '=0')
  else if sLink.StartsWith('http', True) then
    // This build doesn't carry it after all (OnLoadDoc logged that), so the
    // web copy will have to do.
    LCLIntf.OpenURL(sLink);
  UpdateBackButton;
end;

procedure TReadmeTab.Hide;
var
  iLast: Integer;
begin
  iLast := FHistory.Value.Count - 1;
  if (iLast >= 0) and Assigned(FViewer.Value) then
    FHistory.Value.ValueFromIndex[iLast] := IntToStr(FViewer.Value.Position);
  if Assigned(FViewer.Value) then FViewer.Value.Clear;
end;

// The viewer's links, through TSmartHtmlViewer.OnClick, so this sees each
// one before the bridge's own handling. One pointing at a document this
// build carries is taken over: Privacy_Policy.html opens right here, and
// Back returns; README2.html ("More Information") opens outside Filey
// (README_EXTERNAL_DOCS). Anything else is left unhandled: the bridge then
// opens web and mail addresses in the default browser, and THtmlViewer
// scrolls to #anchors itself.
procedure TReadmeTab.LinkClick(Sender: TObject; const SRC: ThtString;
  var Handled: Boolean);
var
  sAnchor: String = '';
  sLink, sLower: String;
begin
  sLink := UTF8Encode(SRC);
  if BundledDocForLink(sLink, sAnchor).IsEmpty then
  begin
    // Not ours, and not something the bridge or THtmlViewer will act on
    // either, so the click would do nothing at all: log it, since that
    // usually means a mangled href (see README.md's links).
    sLower := UTF8LowerCase(Trim(sLink));
    if not (sLower.StartsWith('#') or sLower.StartsWith('http://') or
      sLower.StartsWith('https://') or sLower.StartsWith('ftp://') or
      sLower.StartsWith('mailto:')) then
      DebugLog('Readme tab: link goes nowhere: ' + sLink);
    Exit;
  end;
  Handled := True;
  // Queued rather than loaded here: this runs inside the viewer's own mouse
  // handler, and loading a new page frees the old one.
  FPendingLink := sLink;
  Application.QueueAsyncCall(@DeferredLink, 0);
end;

// Made here rather than in uMain.lfm so the whole feature lives in code.
// Owned by the form, which frees it.
procedure TReadmeTab.SetupBackButton;
begin
  if Assigned(FBackButton) then Exit;
  FBackButton := TBitBtn.Create(Owner);
  FBackButton.Caption := rsReadmeBack;
  FBackButton.Hint := rsReadmeBackHint;
  FBackButton.Glyph.Assign(FBackGlyph);
  FBackButton.AutoSize := True;
  FBackButton.Enabled := False;
  FBackButton.OnClick := @BackClick;
  // TToolBar lays its controls out by row, then by Left: same row as
  // FBesideButton and a smaller Left puts Back first.
  FBackButton.Top := FBesideButton.Top;
  FBackButton.Left := 0;
  FBackButton.Parent := FToolBar;
end;

procedure TReadmeTab.Show;
var
  iLast: Integer;
begin
  FViewer.Setup(FContainer, alClient);
  FViewer.OnClick := @LinkClick;
  SetupBackButton;
  UpdateBackButton;
  if FViewer.Value.GetTextLen > 0 then Exit;
  if FHistory.Value.Count = 0 then FHistory.Value.Add(README_DOCS[0] + '=0');
  iLast := FHistory.Value.Count - 1;
  ShowDoc(FHistory.Value.Names[iLast],
    StrToIntDef(FHistory.Value.ValueFromIndex[iLast], 0));
end;

// Loads ADoc (a README_DOCS name) into the viewer, scrolled to AAnchor when
// that names a place in it, otherwise to APosition. False, with the page on
// show left as it was, if this build doesn't carry ADoc.
function TReadmeTab.ShowDoc(const ADoc: String; APosition: Integer;
  const AAnchor: String): Boolean;
begin
  Result := Assigned(FOnLoadDoc) and FOnLoadDoc(FViewer, ADoc);
  if not Result then Exit;
  if AAnchor.IsEmpty or not FViewer.Value.PositionTo(UTF8Decode(AAnchor)) then
    FViewer.Value.Position := APosition;
end;

function TReadmeTab.ShuttingDown: Boolean;
begin
  Result := Assigned(FOnQueryShuttingDown) and FOnQueryShuttingDown();
end;

procedure TReadmeTab.TranslateTexts;
var
  iLast: Integer;
begin
  if not Assigned(FBackButton) then Exit;
  FBackButton.Caption := rsReadmeBack;
  FBackButton.Hint := rsReadmeBackHint;
  // A hidden tab's viewer is empty (Hide), and Show loads the document in
  // the language of the moment anyway.
  if not Assigned(FViewer.Value) or (FViewer.Value.GetTextLen = 0) then Exit;
  iLast := FHistory.Value.Count - 1;
  if iLast < 0 then Exit;
  // At the top: the same position in a translation is somewhere else.
  ShowDoc(FHistory.Value.Names[iLast], 0);
end;

procedure TReadmeTab.UpdateBackButton;
begin
  if Assigned(FBackButton) then FBackButton.Enabled :=
      FHistory.Value.Count > 1;
end;

destructor TReadmeTab.Destroy;
begin
  Application.RemoveAsyncCalls(Self);
  inherited Destroy;
end;

end.
