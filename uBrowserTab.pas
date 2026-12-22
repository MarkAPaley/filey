{ Filey - uBrowserTab.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uBrowserTab

   What the Browser tab does: loading pages, Back/Forward, link clicks and
   the address box. uBrowser has the pieces (background downloads, the HTML
   simplifier, the data provider); TBrowserTab puts them together around the
   tab's controls, which stay on TForm1 (uMain.lfm) and are handed in.

   TForm1 keeps only what touches the rest of the window: the status bar
   (OnStatusChange; it shows Status), whether the program is closing
   (OnQueryShuttingDown), and which page to show when the tab opens
   (tsBrowserShow calls OpenLater).
============================================================================== }

unit uBrowserTab;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Buttons, StdCtrls, IpHtml, uBrowser, uManagedUtils;

type
  // True once the program has started closing.
  TBrowserQueryEvent = function: Boolean of object;

  TBrowserTab = class(TComponent)
  private
    FBackButton: TSpeedButton;
    // IpHtmlPanel's OpenURL pumps messages while it loads a page, so a
    // second BrowseTo could otherwise start inside the first.
    FBusy: Boolean;
    // Set by Navigate to stop the page that is loading, so that FPendingURL
    // can load instead.
    FCancel: Boolean;
    // The page showing, as the panel spelled it.
    FCurrentURL: String;
    FForwardButton: TSpeedButton;
    FGoButton: TSpeedButton;
    // Set when the page BrowseTo asked for turned out not to be one it can
    // show and went to the system's own program instead (HandPageToSystem).
    FHandedOff: Boolean;
    // Addresses of pages shown, oldest first, and which one is showing.
    // TIpHtmlPanel has GoBack/GoForward of its own, but its GoBack always
    // re-opens the last entry on its stack - the page already showing - so
    // a second Back never goes anywhere.
    FHistory: TSmartStrings;
    FHistoryIndex: Integer;
    // True while BackClick/ForwardClick load a page, so PanelDocumentOpen
    // doesn't treat it as a new page.
    FMovingInHistory: Boolean;
    FOnQueryShuttingDown: TBrowserQueryEvent;
    FOnStatusChange: TNotifyEvent;
    FPanel: TIpHtmlPanel;
    // Address DeferredBrowse opens (link clicks, OpenLater, Navigate), and
    // whether to reload it if it is already showing.
    FPendingForce: Boolean;
    FPendingURL: String;
    FProvider: TFileyHttpDataProvider;
    FStatus: String;
    FUrlEdit: TEdit;
    procedure BackClick(Sender: TObject);
    procedure DeferredBrowse(Data: PtrInt);
    function DownloadPage(const AURL: String): TBrowserDownload;
    procedure ForwardClick(Sender: TObject);
    procedure HandPageToSystem(const AURL: String);
    function LoadImages(const APageURL: String; ASources: TStrings): Integer;
    procedure OpenOutside(const AURL: String);
    procedure PanelDocumentOpen(Sender: TObject);
    procedure PanelHotClick(Sender: TObject);
    procedure RunDownloads(ABatch: TBrowserDownloadBatch; AWorkers: Integer;
      ATimeLimitMs: QWord; const AStatus: String);
    function ShowPage(APage: TBrowserDownload): Boolean;
    procedure ShowStatus;
    function ShuttingDown: Boolean;
    procedure UpdateButtons;
    procedure UrlKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);

  public
    // The controls are TForm1's; they must outlive this (they do: AOwner is
    // the form).
    constructor Create(AOwner: TComponent; APanel: TIpHtmlPanel;
      AUrlEdit: TEdit; ABackButton, AForwardButton,
      AGoButton: TSpeedButton); reintroduce;
    // Lines the toolbar's controls up in the middle of a toolbar
    // AToolbarHeight high.
    procedure AlignToolbar(AToolbarHeight: Integer);
    // Shows AURL. AForce reloads a page that is already showing; without
    // it, asking for the current page does nothing. True if it is showing.
    function BrowseTo(const AURL: String; AForce: Boolean = False): Boolean;
    // Go!: loads the address typed in the box, reloading it if it is
    // already showing.
    procedure GoToTypedAddress;
    // Go! and Enter in the address box. If another page is still loading,
    // that load stops and this address opens as soon as it has.
    procedure Navigate(const AURL: String; AForce: Boolean);
    // Opens AURL once the current event has finished - for callers such as
    // OnShow, which fires before the tab has been laid out.
    procedure OpenLater(const AURL: String; AForce: Boolean);
    // Shows AText as the tab's status (and on the status bar, through
    // OnStatusChange).
    procedure SetStatus(const AText: String);
    // The address box's OnMouseEnter: its hint shows the full address.
    procedure UpdateUrlHint;
    // The address box's OnEditingDone.
    procedure UrlEditingDone;
    // Drops any DeferredBrowse still queued: Application would otherwise
    // call it on a freed object. (TForm1.FormDestroy's RemoveAsyncCalls
    // only catches the form's own.)
    destructor Destroy; override;
    property Busy: Boolean read FBusy;
    property CurrentURL: String read FCurrentURL;
    property OnQueryShuttingDown: TBrowserQueryEvent
      read FOnQueryShuttingDown write FOnQueryShuttingDown;
    property OnStatusChange: TNotifyEvent read FOnStatusChange
      write FOnStatusChange;
    // The status line for the tab; '' when there is nothing to say.
    property Status: String read FStatus;
  end;

implementation

uses
  Controls, Forms, LazUTF8, LCLIntf, LCLType, StrUtils, uBaseUtils,
  uHTTPTrust, uStrings, uUtils;

constructor TBrowserTab.Create(AOwner: TComponent; APanel: TIpHtmlPanel;
  AUrlEdit: TEdit; ABackButton, AForwardButton, AGoButton: TSpeedButton);
begin
  inherited Create(AOwner);
  FPanel := APanel;
  FUrlEdit := AUrlEdit;
  FBackButton := ABackButton;
  FForwardButton := AForwardButton;
  FGoButton := AGoButton;
  // TIpHtmlPanel.OpenURL can't fetch anything without a data provider.
  FProvider := TFileyHttpDataProvider.Create(Self);
  FPanel.DataProvider := FProvider;
  FPanel.OnDocumentOpen := @PanelDocumentOpen;
  FPanel.OnHotClick := @PanelHotClick;
  // btBack was tied to actPrior, which has no OnExecute - and the LCL keeps
  // an action without one disabled - and btForward to nothing at all.
  FBackButton.Action := nil;
  FBackButton.OnClick := @BackClick;
  FBackButton.Hint := rsBackHint;
  FForwardButton.OnClick := @ForwardClick;
  FForwardButton.Hint := rsForwardHint;
  FGoButton.Hint := rsGoHint;
  // The .lfm's 'http://epguides.com/' looked like a page that was showing.
  FUrlEdit.Text := '';
  FUrlEdit.TextHint := rsTypeWebAddressHint;
  FUrlEdit.OnKeyDown := @UrlKeyDown;
  FHistoryIndex := -1;
  UpdateButtons;
end;

procedure TBrowserTab.AlignToolbar(AToolbarHeight: Integer);
begin
  FBackButton.Top := (AToolbarHeight - FBackButton.Height) div 2;
  FForwardButton.Top := (AToolbarHeight - FForwardButton.Height) div 2;
  FUrlEdit.Top := (AToolbarHeight - FUrlEdit.Height) div 2;
  FGoButton.Top := (AToolbarHeight - FGoButton.Height) div 2;
end;

procedure TBrowserTab.BackClick(Sender: TObject);
begin
  if FBusy or (FHistoryIndex <= 0) then Exit;
  FMovingInHistory := True;
  try
    Dec(FHistoryIndex);
    if not BrowseTo(FHistory.Value[FHistoryIndex], True) then
      Inc(FHistoryIndex); // didn't load: still on the same page
  finally
    FMovingInHistory := False;
  end;
  UpdateButtons;
end;

function TBrowserTab.BrowseTo(const AURL: String; AForce: Boolean): Boolean;
var
  Page: TBrowserDownload;
  sURL: String;
begin
  Result := False;
  if FBusy or ShuttingDown then Exit;
  sURL := NormalizeWebAddress(AURL);
  if sURL.IsEmpty then
  begin
    if AURL.IsNotBlank then
      SetStatus(Format(rsNotWebAddress, [Trim(AURL)]));
    Exit;
  end;
  // Only epguides.com pages, so the tab is no general web browser (links
  // to other sites go to the system's browser - PanelHotClick).
  if not IsEpGuidesAddress(sURL) then
  begin
    SetStatus(Format(rsOnlyEpGuidesPages, [sURL]));
    Exit;
  end;
  if (not AForce) and (sURL = FCurrentURL) then Exit(True);
  FBusy := True;
  FCancel := False;
  FHandedOff := False;
  FUrlEdit.Text := sURL; // also clears FUrlEdit.Modified - see UrlEditingDone
  SetStatus(Format(rsLoadingUrl, [sURL]));
  // The window keeps responding while a page loads (RunDownloads), hence
  // the "busy in the background" cursor rather than the hourglass.
  SetAllCursors(crAppStart);
  Page := nil;
  try
    try
      // https:// needs OpenSSL up (and its DLLs, on Windows). Done here,
      // on the main thread, before any download thread uses OpenSSL; a
      // failure is reported like any other below.
      InitOpenSSL;
      Page := DownloadPage(sURL);
      // nil: stopped for another address, or the program is closing.
      if Assigned(Page) then Result := ShowPage(Page);
    except
      on E: Exception do
      begin
        if IsProgrammingError(E) then raise;
        // The address box keeps the address, so a typo can be corrected.
        FStatus := Format(rsCouldNotOpenUrl, [sURL, E.Message]);
        LogError('BrowseTo: could not open ' + sURL, E);
      end;
    end;
  finally
    Page.Free;
    FBusy := False;
    SetAllCursors(crDefault);
  end;
  if ShuttingDown then
  begin
    // Exit was clicked while the page loaded (RunDownloads keeps messages
    // flowing). The main loop can end up waiting for one more event before
    // it sees Application.Terminated - which, with the mouse still, might
    // not come. This wakes it (GTK2: a byte down the pipe its poll
    // watches), so the program closes at once.
    if Assigned(WakeMainThread) then WakeMainThread(Self);
    Exit;
  end;
  if FCancel then
  begin
    // Navigate stopped this page for another; that one opens now.
    FCancel := False;
    Application.QueueAsyncCall(@DeferredBrowse, Ord(FPendingForce));
    Exit;
  end;
  UpdateButtons;
  ShowStatus;
end;

// Opens FPendingURL, queued by PanelHotClick and BrowseTo (for Navigate)
// with Data = 1 - reload even if it is already showing - and by OpenLater.
procedure TBrowserTab.DeferredBrowse(Data: PtrInt);
var
  sURL: String;
begin
  sURL := FPendingURL;
  FPendingURL := '';
  if sURL.IsEmpty or ShuttingDown then Exit;
  BrowseTo(sURL, Data <> 0);
end;

// Fetches AURL on a background thread (see uBrowser) while the window keeps
// responding. The caller frees the result. nil if the load was stopped
// first: another address (Navigate), or the program closing.
function TBrowserTab.DownloadPage(const AURL: String): TBrowserDownload;
var
  Batch: TBrowserDownloadBatch;
  URLs: TSmartStrings;
begin
  URLs.Value.Add(AURL);
  Batch := TBrowserDownloadBatch.Create(URLs.Value, True);
  try
    RunDownloads(Batch, 1, 0, '');
    Result := Batch.TakeFinished(0);
    if Batch.Cancelled then FreeAndNil(Result);
  finally
    Batch.Release;
  end;
end;

procedure TBrowserTab.ForwardClick(Sender: TObject);
begin
  if FBusy or (FHistoryIndex < 0) or
    (FHistoryIndex >= FHistory.Value.Count - 1) then Exit;
  FMovingInHistory := True;
  try
    Inc(FHistoryIndex);
    if not BrowseTo(FHistory.Value[FHistoryIndex], True) then
      Dec(FHistoryIndex); // didn't load: still on the same page
  finally
    FMovingInHistory := False;
  end;
  UpdateButtons;
end;

procedure TBrowserTab.GoToTypedAddress;
begin
  Navigate(FUrlEdit.Text, True);
end;

// For an address that isn't a page the tab can show (a .zip, a PDF): the
// system's own program for it gets it, and the page on show stays.
procedure TBrowserTab.HandPageToSystem(const AURL: String);
begin
  FHandedOff := True;
  if LCLIntf.OpenURL(AURL) then
    FStatus := Format(rsNotWebPageOpenedOutside, [Application.Title, AURL])
  else
    FStatus := Format(rsNotWebPageNoProgram, [AURL]);
  // The page on show hasn't changed, so neither should the address.
  if FCurrentURL.IsNotBlank then FUrlEdit.Text := FCurrentURL;
end;

// Fetches the images of the page about to be shown - several at once, on
// background threads - into FProvider, where IPro finds them instead of
// downloading each one while it paints. ASources are the addresses as
// written in the page (SimplifyHtmlForViewer). Gives up after
// BROWSER_IMAGES_TIME_LIMIT_MS; images not in by then show as IPro's
// placeholder. Returns how many will be missing.
function TBrowserTab.LoadImages(const APageURL: String;
  ASources: TStrings): Integer;
var
  Batch: TBrowserDownloadBatch;
  i: Integer;
  Item: TBrowserDownload;
  sAddress: String;
  Wanted: TSmartStrings;
begin
  Result := 0;
  for i := 0 to ASources.Count - 1 do
  begin
    // Resolved the way IPro resolves it (TIpHtml.BuildPath calls the
    // provider's BuildURL with the page address), so it is the same string
    // IPro will ask GetImage for.
    sAddress := FProvider.BuildURL(APageURL, ASources[i]);
    if (not IsWebAddress(sAddress)) or FProvider.HasImage(sAddress) or
      (Wanted.Value.IndexOf(sAddress) >= 0) then Continue;
    if Wanted.Value.Count >= BROWSER_MAX_IMAGES then Inc(Result)
    else
      Wanted.Value.Add(sAddress);
  end;
  if Wanted.Value.Count = 0 then Exit;
  Batch := TBrowserDownloadBatch.Create(Wanted.Value, False);
  try
    RunDownloads(Batch, BROWSER_IMAGE_WORKERS, BROWSER_IMAGES_TIME_LIMIT_MS,
      Format(rsLoadingImagesFor, [APageURL]));
    for i := 0 to Batch.Count - 1 do
    begin
      Item := Batch.Finished(i);
      if Assigned(Item) and Item.OK then
        FProvider.AddImage(Item.URL, Item.Data)
      else
        Inc(Result);
    end;
  finally
    Batch.Release;
  end;
end;

procedure TBrowserTab.Navigate(const AURL: String; AForce: Boolean);
begin
  if not FBusy then
  begin
    BrowseTo(AURL, AForce);
    Exit;
  end;
  FPendingURL := AURL;
  FPendingForce := AForce;
  FCancel := True;
end;

procedure TBrowserTab.OpenLater(const AURL: String; AForce: Boolean);
begin
  FPendingURL := AURL;
  Application.QueueAsyncCall(@DeferredBrowse, Ord(AForce));
end;

// For an address the tab doesn't show itself - mailto: and the like, or a
// page on another site than epguides.com (IsEpGuidesAddress): the system's
// own program for it gets it, and the page on show stays.
procedure TBrowserTab.OpenOutside(const AURL: String);
begin
  if LCLIntf.OpenURL(AURL) then
    FStatus := Format(rsOpenedOutside, [Application.Title, AURL])
  else
    FStatus := Format(rsNoProgramToOpen, [AURL]);
  if FCurrentURL.IsNotBlank then FUrlEdit.Text := FCurrentURL;
  ShowStatus;
end;

// Fires once the panel has opened a page - whether BrowseTo or Back/Forward
// asked for it.
procedure TBrowserTab.PanelDocumentOpen(Sender: TObject);
var
  List: TStringList;
  sURL: String;
begin
  // CurURL reads MasterFrame.FCurURL without checking MasterFrame first.
  if not Assigned(FPanel.MasterFrame) then Exit;
  sURL := FPanel.CurURL;
  if sURL.IsEmpty then Exit;
  FCurrentURL := sURL;
  FUrlEdit.Text := sURL;
  List := FHistory.Value;
  if FMovingInHistory then
  begin
    // Back/Forward: already in the list. Store it as the panel spelled it.
    if (FHistoryIndex >= 0) and (FHistoryIndex < List.Count) then
      List[FHistoryIndex] := sURL;
  end
  else if (FHistoryIndex < 0) or (List[FHistoryIndex] <> sURL) then
  begin
    // A new page: whatever was "forward" of the old one is dropped.
    while List.Count > FHistoryIndex + 1 do List.Delete(List.Count - 1);
    List.Add(sURL);
    FHistoryIndex := List.Count - 1;
  end;
  UpdateButtons;
end;

// The panel calls this in two cases:
// - a link was clicked. TFileyHttpDataProvider.CanHandle sends every link
//   here, so this decides what happens.
// - a page it was asked to open isn't one it can show. BrowseTo checks
//   pages itself before IPro sees them, so this only happens for a frame
//   of a <frameset> page. HotURL is then its full address.
procedure TBrowserTab.PanelHotClick(Sender: TObject);
var
  IsLinkClick: Boolean;
  sHRef, sURL: String;
begin
  IsLinkClick := FProvider.TakeLinkClicked;
  sHRef := Trim(FPanel.HotURL);
  if sHRef.IsEmpty then Exit;
  if FBusy then
  begin
    // A link clicked while a page loads (the second click of a
    // double-click, say) is ignored. Only the page being loaded is handed
    // off.
    if not IsLinkClick then HandPageToSystem(sHRef);
    Exit; // BrowseTo shows FStatus
  end;
  if sHRef[1] = '#' then
  begin
    FPanel.MakeAnchorVisible(Copy(sHRef, 2, MaxInt));
    Exit;
  end;
  // Links are usually relative to the page they're on.
  sURL := ResolveWebAddress(FCurrentURL, sHRef);
  // mailto: and the like, and pages on other sites than epguides.com.
  if not IsEpGuidesAddress(sURL) then
  begin
    OpenOutside(sURL);
    Exit;
  end;
  // Queued rather than loaded here: this runs inside the page's own mouse
  // handler, and loading a new page frees the old one.
  OpenLater(sURL, True);
end;

// Starts ABatch's downloads on up to AWorkers background threads and keeps
// the window responding until they are done. Stops waiting - cancelling
// whatever is left - after ATimeLimitMs (0: no limit), when Navigate asks
// for another address, or when the program starts closing. AStatus, if
// given, is shown with the progress meanwhile.
procedure TBrowserTab.RunDownloads(ABatch: TBrowserDownloadBatch;
  AWorkers: Integer; ATimeLimitMs: QWord; const AStatus: String);
var
  LastShown, Start: QWord;
begin
  // Also what stops the downloads in a build without threads, where
  // StartBrowserDownloads does them itself and returns when they're done.
  if ATimeLimitMs > 0 then ABatch.Deadline := GetTickCount64 + ATimeLimitMs;
  StartBrowserDownloads(ABatch, AWorkers);
  Start := GetTickCount64;
  LastShown := 0;
  while not ABatch.AllDone do
  begin
    if FCancel or ShuttingDown or Application.Terminated or
      ((ATimeLimitMs > 0) and (GetTickCount64 - Start >= ATimeLimitMs)) then
    begin
      ABatch.Cancel;
      Exit;
    end;
    if (AStatus <> '') and (GetTickCount64 - LastShown >= 250) then
    begin
      SetStatus(Format(rsBatchProgress, [AStatus, ABatch.DoneCount,
        ABatch.Count]));
      LastShown := GetTickCount64;
    end;
    Application.ProcessMessages;
    Sleep(10);
  end;
end;

procedure TBrowserTab.SetStatus(const AText: String);
begin
  FStatus := AText;
  ShowStatus;
end;

// Shows APage, fetched by DownloadPage: an HTML page (simplified, with its
// images fetched first), an image, or text. Anything else goes to the
// system's own program. True if it is now showing in the panel.
function TBrowserTab.ShowPage(APage: TBrowserDownload): Boolean;
var
  ImageSources: TSmartStrings;
  iMissing: Integer;
  sData, sImageURL, sPageURL, sTitle: String;
begin
  Result := False;
  // Redirects included - relative links on the page are relative to this.
  sPageURL := APage.FinalURL;
  // An epguides address that redirected to another site.
  if not IsEpGuidesAddress(sPageURL) then
  begin
    FHandedOff := True;
    OpenOutside(sPageURL);
    Exit;
  end;
  if APage.NotViewable then
  begin
    HandPageToSystem(sPageURL);
    Exit;
  end;
  if not APage.OK then raise Exception.Create(APage.ErrorText);
  // Before anything is added for this page, so none of it is thrown away.
  FProvider.TrimImageCache;
  case BrowserContentKind(APage.ContentType, APage.Data) of
    bckHtml: sData := SimplifyHtmlForViewer(APage.Data, ImageSources.Value);
    bckText: sData := PlainTextAsHtml(APage.Data);
    bckImage:
      begin
        // A page holding just the image, which IPro then asks GetImage for
        // - by this same address, so that is the cache key too.
        sImageURL := StringReplace(sPageURL, '"', '%22', [rfReplaceAll]);
        FProvider.AddImage(sImageURL, APage.Data);
        sData := ImagePageHtml(sImageURL);
      end;
    else
      begin
        HandPageToSystem(sPageURL);
        Exit;
      end;
  end;
  // Everything is shown as HTML by now, the image and the text included.
  FProvider.SetDocument(sPageURL, 'text/html', sData);
  iMissing := LoadImages(sPageURL, ImageSources.Value);
  if FCancel or ShuttingDown then Exit;
  FPanel.OpenURL(sPageURL);
  // IPro handed it over after all (a frame it can't show).
  if FHandedOff then Exit;
  Result := True;
  sTitle := Trim(FPanel.Title);
  FStatus := IfThen(sTitle.IsEmpty, FCurrentURL,
    sb([sTitle, '  -  ', FCurrentURL]));
  if iMissing > 0 then
    FStatus := Format(rsImagesNotLoaded, [FStatus, iMissing]);
end;

procedure TBrowserTab.ShowStatus;
begin
  if Assigned(FOnStatusChange) then FOnStatusChange(Self);
end;

function TBrowserTab.ShuttingDown: Boolean;
begin
  Result := Assigned(FOnQueryShuttingDown) and FOnQueryShuttingDown();
end;

procedure TBrowserTab.UpdateButtons;
begin
  FBackButton.Enabled := FHistoryIndex > 0;
  FForwardButton.Enabled := (FHistoryIndex >= 0) and
    (FHistoryIndex < FHistory.Value.Count - 1);
end;

procedure TBrowserTab.UpdateUrlHint;
begin
  // Used to copy the address into the box, which threw away whatever was
  // being typed there. Shows the full address of the page in the hint
  // instead, for when it is wider than the box.
  if FCurrentURL.IsEmpty then FUrlEdit.Hint := rsTypeWebAddressHint
  else
    FUrlEdit.Hint := sb([Format(rsShowingUrlHint, [FCurrentURL]), LineEnding,
      rsTypeWebAddressHint]);
end;

procedure TBrowserTab.UrlEditingDone;
begin
  // EditingDone fires on Enter and also whenever focus leaves the box, so
  // only an address the user has actually typed is loaded. Modified is
  // cleared whenever the program sets Text (BrowseTo, PanelDocumentOpen).
  // Go! reloads regardless.
  if not FUrlEdit.Modified then Exit;
  Navigate(FUrlEdit.Text, False);
end;

// Ctrl+Enter: the typed name completed with "www." and ".com"
// (CompleteWebAddress), and loaded. The completed address goes in the box
// first, which clears Modified: the Enter's EditingDone, which follows on
// the key's release, then leaves it alone.
procedure TBrowserTab.UrlKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
var
  sURL: String;
begin
  if (Key <> VK_RETURN) or (Shift <> [ssCtrl]) then Exit;
  Key := 0;
  sURL := CompleteWebAddress(FUrlEdit.Text);
  if sURL.IsNotEmpty then FUrlEdit.Text := sURL;
  Navigate(FUrlEdit.Text, False);
end;

destructor TBrowserTab.Destroy;
begin
  Application.RemoveAsyncCalls(Self);
  inherited Destroy;
end;

end.
