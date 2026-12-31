{ Filey - uSourceCodeTab.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uSourceCodeTab

   About > Source Code: one tab per source file FILEY-SRC.ZIP carries, each
   a read-only TSynEdit under a find box with Next and Previous buttons,
   and above the tabs a drop-down that lists them and filters the list as
   you type.

   TSourceCodeTab is handed the tab's controls, which stay on TForm1
   (uMain.lfm): the page control the tabs go in, the drop-down, and what
   each editor borrows (images, highlighter, popup menu, starting font).
   It makes the tabs when asked (Build) and frees them again (Clear), as
   the form did: leaving the tab frees them all. The status bar stays on
   TForm1 too; OnStatusChange says when what it shows for this tab has
   changed.

   The tabs' order (SourceTabRank, SortSourceFileNames) needs no window and
   is tested in tests/tcSourceCodeTab.pas.
============================================================================== }

unit uSourceCodeTab;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ComCtrls, Controls, Graphics, ImgList, IniFiles, Menus,
  StdCtrls, SynEdit, SynEditHighlighter, uManagedUtils;

type
  TSourceCodeTab = class(TComponent)
  private
    FCombo: TComboBox;
    // True while code, not the user, changes FCombo, so its OnChange
    // doesn't take that for typing.
    FComboUpdating: Boolean;
    // What each new editor's font starts as (the status bar's font).
    FEditorFont: TFont;
    FHighlighter: TSynCustomHighlighter;
    FImages: TCustomImageList;
    // The filey.ini section the editors' fonts are saved in.
    FIniSection: String;
    // Keeps track of the tabs Build makes. FPages owns them; see Clear.
    FManager: TSourceViewManager;
    FOnStatusChange: TNotifyEvent;
    FPages: TPageControl;
    FPopupMenu: TPopupMenu;
    // Which way Enter in a find box searches: the way Next or Previous was
    // last clicked.
    FSearchForward: Boolean;
    // A find box is half this control's width.
    FWidthOf: TControl;
    procedure AddSheet(const AFileName: String);
    procedure ComboChange(Sender: TObject);
    procedure ComboKeyDown(Sender: TObject; var Key: word;
      Shift: TShiftState);
    procedure ComboSelect(Sender: TObject);
    procedure DoStatusChange;
    procedure EditorEnter(Sender: TObject);
    procedure EditorKeyDown(Sender: TObject; var Key: word;
      Shift: TShiftState);
    procedure EditorStatusChange(Sender: TObject; Changes: TSynStatusChanges);
    procedure FillCombo(const AFilter: String);
    procedure FindBoxButtonClick(Sender: TObject);
    procedure FindBoxChange(Sender: TObject);
    procedure FindBoxKeyDown(Sender: TObject; var Key: word;
      Shift: TShiftState);
    procedure FindBoxKeyUp(Sender: TObject; var Key: word;
      Shift: TShiftState);
    procedure FindNext(Sender: TObject);
    procedure FindPrevious(Sender: TObject);
    function PageOfName(const AName: String): Integer;
    procedure PagesChange(Sender: TObject);
    procedure SetFonts(AIni: TIniFile);
    procedure ShowActiveFileInCombo;
    procedure ShowPage(APageIndex: Integer; AFocusEditor: Boolean);

  protected
    procedure Notification(AComponent: TComponent;
      Operation: TOperation); override;

  public
    // APages and ACombo are the tab's (uMain.lfm); their events are taken
    // over here. AImages, AHighlighter, APopupMenu and AEditorFont go to
    // every editor Build makes; AWidthOf sizes the find boxes. All of
    // them are TForm1's and outlive this (AOwner is the form).
    constructor Create(AOwner: TComponent; APages: TPageControl;
      ACombo: TComboBox; AImages: TCustomImageList;
      AHighlighter: TSynCustomHighlighter; APopupMenu: TPopupMenu;
      AEditorFont: TFont; AWidthOf: TControl; const AIniSection: String);
      reintroduce;
    // The editor on the tab on view, or nil when there are no tabs.
    function ActiveEditor: TSynEdit;
    // The file name on the tab on view; '' when there are no tabs.
    function ActiveFileName: String;
    // Makes a tab for each source file in the zip AZipFileName (its
    // contents are read from the copy inside the executable), with the
    // font AIni has for it, and shows the first. Does nothing if the tabs
    // are already there. The number of tabs.
    function Build(const AZipFileName: String; AIni: TIniFile): Integer;
    // Frees every tab and empties the drop-down.
    procedure Clear;
    function IsEmpty: Boolean;
    // SaveFont for the tab on view.
    procedure SaveActiveFont(AIni: TIniFile);
    // Writes AEdit's font to AIni, keyed by its tab's Name, so a font
    // follows its file rather than the tab's position. Build reads it back.
    procedure SaveFont(AIni: TIniFile; APage: TTabSheet; AEdit: TSynEdit);
    // SaveFont for every tab.
    procedure SaveFonts(AIni: TIniFile);
    // The find box's clear button, and Next and Previous, are enabled only
    // while the box has text in it.
    procedure UpdateSearchButtons;
    // Hands APages' and ACombo's events back and frees the tabs, whose
    // events come here, if those two are still there.
    destructor Destroy; override;
    // The tab on view, or its editor's caret or read-only state, changed.
    property OnStatusChange: TNotifyEvent
      read FOnStatusChange write FOnStatusChange;
  end;

// Where a file goes in the Source Code tabs' order: uMain.pas, then
// uMain.lfm, then the other units and forms, then the project files
// (filey.lpi, filey.lpr).
function SourceTabRank(const AFileName: String): Integer;

// Puts AList's file names in the Source Code tabs' order: by SourceTabRank,
// then alphabetically by file name, ignoring case (uBrowser.pas before
// uBrowserTab.pas).
procedure SortSourceFileNames(AList: TStringList);

implementation

uses
  Buttons, EditBtn, ExtCtrls, Forms, LazUTF8, LCLType, Math, SynEditMouseCmds,
  SynEditTypes, SynHighlighterPas, Zipper, uResourceExtractor, uStrings,
  uUtils;

const
  // Which files get a tab.
  SOURCE_EXTENSIONS = '.lpi,.lpr,.pas,.lfm';

// Gives the Pascal highlighter Filey's colours.
procedure ApplyStandardColors(const ASynEdit: TSynEdit);
const
  clOrange = TColor($00A5FF);
  clWhiteSmoke = TColor($F5F5F5);
var
  FP: TSynFreePascalSyn;
  Guard: TDataLayoutGuard;
begin
  if not (ASynEdit.Highlighter is TSynFreePascalSyn) then Exit;
  FP := TSynFreePascalSyn(ASynEdit.Highlighter);
  Guard := TDataLayoutGuard.CreateLayOut(ASynEdit);
  ASynEdit.Color := clWhiteSmoke;
  ASynEdit.ReadOnly := True;
  // By name: Attribute[] is indexed by the order the highlighter keeps its
  // attributes in, not by its token kinds (tkComment, ...).
  FP.CommentAttri.Foreground := clGreen;
  FP.DirectiveAttri.Foreground := clMaroon;
  FP.KeyAttri.Foreground := clBlue;
  FP.KeyAttri.Style := [fsBold];
  FP.NumberAttri.Foreground := clOrange;
  FP.StringAttri.Foreground := clGray;
  FP.SymbolAttri.Foreground := clNavy;
end;

function CompareSourceTabs(List: TStringList;
  Index1, Index2: Integer): Integer;
begin
  Result := SourceTabRank(List[Index1]) - SourceTabRank(List[Index2]);
  if Result = 0 then Result :=
      CompareText(ExtractFileName(List[Index1]),
      ExtractFileName(List[Index2]));
end;

procedure SortSourceFileNames(AList: TStringList);
begin
  AList.CustomSort(@CompareSourceTabs);
end;

function SourceTabRank(const AFileName: String): Integer;
var
  sExt, sName: String;
begin
  sName := ExtractFileName(AFileName);
  sExt := LowerCase(ExtractFileExt(sName));
  if CompareText(sName, 'uMain.pas') = 0 then Result := 0
  else if CompareText(sName, 'uMain.lfm') = 0 then Result := 1
  else if (sExt = '.lpi') or (sExt = '.lpr') then Result := 3
  else Result := 2;
end;

{ TSourceCodeTab }

constructor TSourceCodeTab.Create(AOwner: TComponent;
  APages: TPageControl; ACombo: TComboBox; AImages: TCustomImageList;
  AHighlighter: TSynCustomHighlighter; APopupMenu: TPopupMenu;
  AEditorFont: TFont; AWidthOf: TControl; const AIniSection: String);
begin
  inherited Create(AOwner);
  FPages := APages;
  FCombo := ACombo;
  FImages := AImages;
  FHighlighter := AHighlighter;
  FPopupMenu := APopupMenu;
  FEditorFont := AEditorFont;
  FWidthOf := AWidthOf;
  FIniSection := AIniSection;
  FSearchForward := True;
  FPages.OnChange := @PagesChange;
  FCombo.OnChange := @ComboChange;
  FCombo.OnKeyDown := @ComboKeyDown;
  FCombo.OnSelect := @ComboSelect;
  // So Destroy knows if either went first (Notification).
  FPages.FreeNotification(Self);
  FCombo.FreeNotification(Self);
end;

function TSourceCodeTab.ActiveEditor: TSynEdit;
var
  i: Integer;
  Page: TTabSheet;
begin
  Result := nil;
  if (FPages.PageCount = 0) or (FPages.ActivePage = nil) then Exit;
  Page := FPages.ActivePage;
  for i := 0 to Page.ComponentCount - 1 do
    if Page.Components[i] is TSynEdit then Exit(TSynEdit(Page.Components[i]));
end;

function TSourceCodeTab.ActiveFileName: String;
begin
  if Assigned(FPages.ActivePage) then Result := FPages.ActivePage.Caption
  else Result := '';
end;

// Makes the tab for AFileName as tab FManager.GetCount - 1 (its page
// index: Build sorts the names first), loaded from the zip inside the
// executable. Its controls are named by that index.
procedure TSourceCodeTab.AddSheet(const AFileName: String);
var
  bn, bp: TBitBtn;
  eb: TEditButton;
  Guard: TDataLayoutGuard;
  i: Integer;
  MS: TSmartMemoryStream;
  pn: TPanel;
  Sheet: TTabSheet;
  se: TSynEdit;
  SrcStream: TMemoryStream;
  UniqueSuffix: String;
begin
  Guard := TDataLayoutGuard.CreateLayOut(FPages);
  FManager.AddSourceView(FPages, efn(AFileName), AFileName);
  i := FManager.GetCount - 1;
  Sheet := FManager.GetTabSheet(i);
  Sheet.PageControl := FPages;
  Sheet.Caption := efn(AFileName);
  Sheet.ImageIndex := IfThen(UTF8ContainsText('.pas,.lpr',
    LowerCase(ExtractFileExt(AFileName))), 1, 0);
  UniqueSuffix := i.ToString;
  // The find box, Next and Previous, in a panel above the editor.
  pn := FManager.GetPanel(i);
  pn.Align := alTop;
  pn.AutoSize := False;
  pn.Caption := '';
  pn.Height := 44;
  eb := FManager.GetEditButton(i);
  eb.Name := 'EditButton' + UniqueSuffix;
  eb.Caption := '';
  eb.Align := alLeft;
  eb.AutoSelect := True;
  eb.AutoSize := True;
  eb.ButtonHint := rsClearFindHint;
  eb.ButtonWidth := 38;
  eb.Button.Caption := ''; // no '..'
  eb.Button.AutoSize := True;
  eb.DirectInput := True;
  eb.Enabled := True;
  eb.Height := 44;
  eb.Hint := rsFindTextHint;
  eb.ImageIndex := 3;
  eb.Images := FImages;
  eb.ImageWidth := 32;
  eb.NumGlyphs := 1;
  eb.Parent := pn;
  eb.PasswordChar := #0;
  eb.TabOrder := 1;
  eb.Width := FWidthOf.ClientWidth div 2;
  // Events last, so setting up doesn't fire them.
  eb.OnButtonClick := @FindBoxButtonClick;
  eb.OnChange := @FindBoxChange;
  eb.OnKeyDown := @FindBoxKeyDown;
  eb.OnKeyUp := @FindBoxKeyUp;
  // Nothing to search for yet. Disabled from the start, so that showing the
  // tab can't focus Next, only for UpdateSearchButtons to disable it.
  eb.Button.Enabled := False;
  bn := FManager.GetBitBtnNext(i);
  bn.Name := 'BitBtnNext' + UniqueSuffix;
  bn.Caption := '';
  bn.Align := alLeft;
  bn.AutoSize := True;
  bn.BorderSpacing.CellAlignHorizontal := ccaFill;
  bn.BorderSpacing.CellAlignVertical := ccaFill;
  bn.GlyphShowMode := gsmApplication;
  bn.Height := 50;
  bn.Hint := rsFindNextHint;
  bn.ImageIndex := 18;
  bn.Images := FImages;
  bn.ImageWidth := 32;
  bn.Kind := bkCustom;
  bn.Parent := pn;
  bn.Spacing := 4;
  bn.TabOrder := 0;
  bn.Width := 48;
  bn.OnClick := @FindNext;
  bn.Enabled := False;
  bp := FManager.GetBitBtnPrev(i);
  bp.Name := 'BitBtnPrev' + UniqueSuffix;
  bp.Caption := '';
  bp.Align := alLeft;
  bp.AutoSize := True;
  bp.BorderSpacing.CellAlignHorizontal := ccaFill;
  bp.BorderSpacing.CellAlignVertical := ccaFill;
  bp.GlyphShowMode := gsmAlways;
  bp.Height := 44;
  bp.Hint := rsFindPreviousHint;
  bp.ImageIndex := 19;
  bp.Images := FImages;
  bp.ImageWidth := 32;
  bp.Kind := bkCustom;
  bp.NumGlyphs := 1;
  bp.Parent := pn;
  bp.Spacing := 4;
  bp.TabOrder := 2;
  bp.Width := 48;
  bp.OnClick := @FindPrevious;
  bp.Enabled := False;
  // The editor.
  se := FManager.GetSynEdit(i);
  se.Name := 'SynEdit' + UniqueSuffix;
  se.Caption := '';
  se.Align := alClient;
  se.Font.Assign(FEditorFont);
  se.Font.Style := [];
  se.Font.Pitch := Graphics.fpFixed;
  se.Gutter.Color := $00F0F0F0;
  se.Gutter.LineNumberPart.Index := $00AF912B;
  se.Highlighter := FHighlighter;
  se.Hint := rsSourceCodeHint;
  se.PopupMenu := FPopupMenu;
  se.ReadOnly := True;
  se.MouseOptions := [emCtrlWheelZoom];
  se.OnEnter := @EditorEnter;
  se.OnKeyDown := @EditorKeyDown;
  se.OnStatusChange := @EditorStatusChange;
  ApplyStandardColors(se);
  // MS.Value on the LEFT of ':=' is SetValue; MS.Value inside Assigned()
  // is the LAZY getter, which creates a fresh empty TMemoryStream whenever
  // FStream is nil - so test ReadFromEmbeddedZip's own return value, or a
  // file missing from the zip silently loads an empty editor.
  SrcStream := ReadFromEmbeddedZip(AFileName);
  if Assigned(SrcStream) then
  begin
    MS.Value := SrcStream; // MS owns it from here on
    MS.Value.Position := 0;
    se.Lines.LoadFromStream(MS.Value);
  end
  else
    LogError('Could not read from source zip: ' + AFileName);
  se.ReadOnly := True;
  if i = 0 then
  begin
    FPages.ActivePageIndex := 0;
    if GetParentForm(FPages) <> nil then
      GetParentForm(FPages).ActiveControl := se;
    SafeSetFocus(se);
  end;
  // No se.EndUpdate: there is no matching BeginUpdate. (The guard is on
  // FPages, a TPageControl, so it takes the DisableAutoSizing/DisableAlign
  // branch, not BeginUpdate.) An unpaired EndUpdate drives SynEdit's
  // paint-lock counter to -1, and later repaints get silently dropped.
end;

function TSourceCodeTab.Build(const AZipFileName: String;
  AIni: TIniFile): Integer;

  // Every tab under one layout lock, so the whole batch gets a single
  // layout pass. The guard is released when this returns - before the
  // focus code below, which needs the new controls to have window handles
  // (the LCL makes those only once layout runs).
  procedure BuildSheets;
  var
    Guard: TDataLayoutGuard;
    i: Integer;
    s: String;
    Names: TSmartStrings;
    z: TUnZipper;
    zSmart: TSmartUnZipper;
  begin
    Guard := TDataLayoutGuard.CreateLayOut(FPages);
    z := zSmart.Value;
    z.FileName := AZipFileName;
    // Examine() only reads the central directory to fill z.Entries; it
    // decompresses nothing.
    z.Examine;
    for i := 0 to z.Entries.Count - 1 do
    begin
      s := z.Entries[i].ArchiveFileName;
      if UTF8ContainsText(SOURCE_EXTENSIONS, ExtractFileExt(s)) then
        Names.Value.Add(s);
    end;
    // Sorted before any tab is made: AddSheet names each tab's controls by
    // its index, which must stay its page index.
    SortSourceFileNames(Names.Value);
    for s in Names.Value do AddSheet(s);
  end;

begin
  Result := FPages.PageCount;
  if Result <> 0 then Exit;
  BuildSheets;
  Result := FPages.PageCount;
  if FManager.GetCount = 0 then Exit;
  SetFonts(AIni);
  FPages.Realign; // the fonts change the new children's sizes
  // Layout has run, so the first editor now has a handle and is Showing.
  // SetFocus also makes it the form's ActiveControl.
  FPages.ActivePageIndex := 0;
  // The drop-down lists the tabs in the same order, so a file can be
  // picked without scrolling the tab row.
  ShowActiveFileInCombo;
  SafeSetFocus(FManager.GetSynEdit(0));
  UpdateSearchButtons;
end;

procedure TSourceCodeTab.Clear;
begin
  FManager.Clear; // returns at once if already empty
  FComboUpdating := True;
  try
    FCombo.Items.Clear;
    FCombo.Text := '';
  finally
    FComboUpdating := False;
  end;
end;

// Typing in the drop-down filters its list to the file names containing
// the text. A whole file name - one picked from the list, or typed in
// full - brings back the whole list instead of a list of one.

// A whole file name also shows that file's tab here, not only in
// ComboSelect: GTK2 reports a click in the list as a change first, and
// only then looks for the item picked - which the list refilled here no
// longer has, so OnSelect never comes.
procedure TSourceCodeTab.ComboChange(Sender: TObject);
var
  iCaret, iPage: Integer;
  sText: String;
begin
  if FComboUpdating or (FPages.PageCount = 0) then Exit;
  sText := FCombo.Text;
  iCaret := FCombo.SelStart;
  FComboUpdating := True;
  try
    iPage := PageOfName(sText);
    if iPage >= 0 then ShowPage(iPage, False) // refills the whole list
    else FillCombo(sText);
    // Some widgetsets empty the box along with its list.
    if FCombo.Text <> sText then FCombo.Text := sText;
    FCombo.SelStart := iCaret;
    FCombo.SelLength := 0;
  finally
    FComboUpdating := False;
  end;
end;

// Enter: a whole file name, or the only one left in the filtered list,
// opens that file's tab and moves into its editor; with several left, the
// list drops down to choose from. Escape: back to the active tab's name
// and the full list. While the list is down, both keys are the list's own.
procedure TSourceCodeTab.ComboKeyDown(Sender: TObject;
  var Key: word; Shift: TShiftState);
var
  iPage: Integer;
begin
  if (Shift <> []) or FCombo.DroppedDown or (FPages.PageCount = 0) then Exit;
  case Key of
    VK_RETURN:
    begin
      Key := 0;
      iPage := PageOfName(FCombo.Text);
      if (iPage < 0) and (FCombo.Items.Count = 1) then
        iPage := PtrInt(FCombo.Items.Objects[0]);
      if iPage >= 0 then ShowPage(iPage, True)
      else if FCombo.Items.Count > 1 then FCombo.DroppedDown := True;
    end;
    VK_ESCAPE:
    begin
      Key := 0;
      ShowActiveFileInCombo;
      FCombo.SelectAll;
    end;
  end;
end;

// A file picked from the list: its tab is shown at once, but the focus
// stays here, so the list can still be stepped through with the arrow
// keys (Enter then moves into the editor).
procedure TSourceCodeTab.ComboSelect(Sender: TObject);
var
  i: Integer;
begin
  if FComboUpdating then Exit;
  i := FCombo.ItemIndex;
  if (i < 0) or (i >= FCombo.Items.Count) then Exit;
  ShowPage(PtrInt(FCombo.Items.Objects[i]), False);
end;

procedure TSourceCodeTab.DoStatusChange;
begin
  if Assigned(FOnStatusChange) then FOnStatusChange(Self);
end;

procedure TSourceCodeTab.EditorEnter(Sender: TObject);
begin
  SafeSetFocus(Sender as TControl);
end;

procedure TSourceCodeTab.EditorKeyDown(Sender: TObject;
  var Key: word; Shift: TShiftState);
var
  p: Integer;
begin
  case Key of
    VK_F3:
    begin
      // F3: find next; Shift+F3: find previous.
      if ssShift in Shift then FindPrevious(Sender)
      else FindNext(Sender);
      Key := 0;
    end;
    VK_F:
    begin
      // Ctrl+F: into the find box.
      if not (ssCtrl in Shift) then Exit;
      p := FPages.ActivePageIndex;
      if (p >= 0) and (p < FManager.GetCount) then
        SafeSetFocus(FManager.GetEditButton(p));
      Key := 0;
    end;
  end;
end;

procedure TSourceCodeTab.EditorStatusChange(Sender: TObject;
  Changes: TSynStatusChanges);
begin
  // Every editor fires this while loading; only the visible one matters.
  if Sender <> ActiveEditor then Exit;
  if Changes * [scCaretX, scCaretY, scReadOnly] <> [] then DoStatusChange;
end;

// The drop-down's list: the tabs whose file names contain AFilter,
// ignoring case (all of them when AFilter is empty); each item's
// Objects[] is its tab's page index.
procedure TSourceCodeTab.FillCombo(const AFilter: String);
var
  i: Integer;
  sNeedle: String;
  WasUpdating: Boolean;
begin
  sNeedle := UTF8LowerCase(AFilter);
  WasUpdating := FComboUpdating;
  FComboUpdating := True;
  FCombo.Items.BeginUpdate;
  try
    FCombo.Items.Clear;
    for i := 0 to FPages.PageCount - 1 do
      if (sNeedle = '') or (Pos(sNeedle, UTF8LowerCase(
        FPages.Pages[i].Caption)) > 0) then
        FCombo.Items.AddObject(FPages.Pages[i].Caption, TObject(PtrInt(i)));
  finally
    FCombo.Items.EndUpdate;
    FComboUpdating := WasUpdating;
  end;
end;

// The find box's clear button.
procedure TSourceCodeTab.FindBoxButtonClick(Sender: TObject);
begin
  if Sender is TEditButton then TEditButton(Sender).Text := '';
  FSearchForward := True;
  UpdateSearchButtons;
end;

// Searches as you type (forward only).
procedure TSourceCodeTab.FindBoxChange(Sender: TObject);
var
  p: Integer;
begin
  p := FPages.ActivePageIndex;
  if (p < 0) or (p >= FManager.GetCount) then Exit;
  if FSearchForward then FManager.GetSynEdit(p).SearchReplace(
      FManager.GetEditButton(p).Text,
      '', []);
end;

// Enter repeats the last direction; F3 is Next, Shift+F3 Previous.
procedure TSourceCodeTab.FindBoxKeyDown(Sender: TObject;
  var Key: word; Shift: TShiftState);
begin
  if (FPages.PageCount = 0) or (FPages.ActivePageIndex < 0) then Exit;
  case Key of
    VK_RETURN:
      if FSearchForward then FindNext(Sender)
      else FindPrevious(Sender);
    VK_F3:
      if ssShift in Shift then FindPrevious(Sender)
      else FindNext(Sender);
  end;
end;

procedure TSourceCodeTab.FindBoxKeyUp(Sender: TObject;
  var Key: word; Shift: TShiftState);
begin
  UpdateSearchButtons;
end;

procedure TSourceCodeTab.FindNext(Sender: TObject);
var
  p: Integer;
begin
  p := FPages.ActivePageIndex;
  if (p < 0) or (p >= FManager.GetCount) then Exit;
  FSearchForward := True;
  FManager.GetSynEdit(p).SearchReplace(FManager.GetEditButton(p).Text,
    '', []);
end;

procedure TSourceCodeTab.FindPrevious(Sender: TObject);
var
  p: Integer;
begin
  p := FPages.ActivePageIndex;
  if (p < 0) or (p >= FManager.GetCount) then Exit;
  FSearchForward := False;
  FManager.GetSynEdit(p).SearchReplace(FManager.GetEditButton(p).Text,
    '', [ssoBackwards]);
end;

function TSourceCodeTab.IsEmpty: Boolean;
begin
  Result := FPages.PageCount = 0;
end;

procedure TSourceCodeTab.Notification(AComponent: TComponent;
  Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation <> opRemove then Exit;
  if AComponent = FPages then
  begin
    FPages := nil;
    FManager.Forget; // FPages frees its tabs itself
  end
  else if AComponent = FCombo then FCombo := nil;
end;

function TSourceCodeTab.PageOfName(const AName: String): Integer;
begin
  for Result := 0 to FPages.PageCount - 1 do
    if UTF8CompareText(FPages.Pages[Result].Caption, AName) = 0 then Exit;
  Result := -1;
end;

procedure TSourceCodeTab.PagesChange(Sender: TObject);
var
  Syn: TSynEdit;
begin
  if FPages.ActivePage = nil then Exit;
  // Only if the editor is still empty: from a file of that name on disk.
  Syn := ActiveEditor;
  if Assigned(Syn) and (Syn.Lines.Count = 0) and
    FileExists(FPages.ActivePage.Caption) then
    Syn.Lines.LoadFromFile(FPages.ActivePage.Caption);
  UpdateSearchButtons;
  DoStatusChange;
  ShowActiveFileInCombo;
end;

procedure TSourceCodeTab.SaveActiveFont(AIni: TIniFile);
begin
  SaveFont(AIni, FPages.ActivePage, ActiveEditor);
end;

procedure TSourceCodeTab.SaveFont(AIni: TIniFile; APage: TTabSheet;
  AEdit: TSynEdit);
begin
  if not (Assigned(AIni) and Assigned(APage) and Assigned(AEdit)) then Exit;
  AIni.WriteString(FIniSection, APage.Name + '.Font.Name', AEdit.Font.Name);
  AIni.WriteInteger(FIniSection, APage.Name + '.Font.Size', AEdit.Font.Size);
end;

procedure TSourceCodeTab.SaveFonts(AIni: TIniFile);
var
  i: Integer;
begin
  for i := 0 to FManager.GetCount - 1 do
    SaveFont(AIni, FManager.GetTabSheet(i), FManager.GetSynEdit(i));
end;

// Each editor's saved font (see SaveFont); the font AddSheet gave it when
// there is none.
procedure TSourceCodeTab.SetFonts(AIni: TIniFile);
var
  i: Integer;
  Page: TTabSheet;
  Syn: TSynEdit;
begin
  if not Assigned(AIni) then Exit;
  for i := 0 to FManager.GetCount - 1 do
  begin
    Page := FManager.GetTabSheet(i);
    Syn := FManager.GetSynEdit(i);
    Syn.Font.Name := AIni.ReadString(FIniSection, Page.Name +
      '.Font.Name', Syn.Font.Name);
    Syn.Font.Size := AIni.ReadInteger(FIniSection, Page.Name +
      '.Font.Size', Syn.Font.Size);
  end;
end;

// The full list, with the active tab's file name in the box.
procedure TSourceCodeTab.ShowActiveFileInCombo;
var
  WasUpdating: Boolean;
begin
  // Also called from inside ComboChange (through ShowPage), which is not
  // done with FCombo yet: so the flag is put back, not cleared.
  WasUpdating := FComboUpdating;
  FComboUpdating := True;
  try
    FillCombo('');
    // Items are in page order here, so the indexes are the same.
    FCombo.ItemIndex := FPages.ActivePageIndex;
  finally
    FComboUpdating := WasUpdating;
  end;
end;

// Setting ActivePageIndex in code doesn't fire FPages' OnChange, so
// PagesChange is called here to do what a click on the tab would.
procedure TSourceCodeTab.ShowPage(APageIndex: Integer; AFocusEditor: Boolean);
begin
  if (APageIndex < 0) or (APageIndex >= FPages.PageCount) then Exit;
  if FPages.ActivePageIndex <> APageIndex then
  begin
    FPages.ActivePageIndex := APageIndex;
    PagesChange(FPages);
  end
  else
    ShowActiveFileInCombo;
  if AFocusEditor then SafeSetFocus(ActiveEditor);
end;

procedure TSourceCodeTab.UpdateSearchButtons;
var
  b: Boolean;
  p: Integer;
  eb: TEditButton;
begin
  p := FPages.ActivePageIndex;
  if (p < 0) or (p >= FManager.GetCount) then Exit;
  eb := FManager.GetEditButton(p);
  b := eb.Text <> '';
  // Disabling the button that has the focus would send the focus out of
  // the tab, so the find box takes it first.
  if not b and (FManager.GetBitBtnNext(p).Focused or
    FManager.GetBitBtnPrev(p).Focused) then SafeSetFocus(eb);
  eb.Button.Enabled := b;
  FManager.GetBitBtnNext(p).Enabled := b;
  FManager.GetBitBtnPrev(p).Enabled := b;
end;

destructor TSourceCodeTab.Destroy;
begin
  FOnStatusChange := nil;
  if Assigned(FPages) then FPages.OnChange := nil;
  if Assigned(FCombo) then
  begin
    FCombo.OnChange := nil;
    FCombo.OnKeyDown := nil;
    FCombo.OnSelect := nil;
  end;
  FManager.Clear; // none left if FPages went first (Notification)
  inherited Destroy;
end;

end.
