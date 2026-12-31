{ Filey - tcReadmeLinks.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcReadmeLinks;

{ Which links in the Readme tab's documents point at a document this build
  carries (uReadmeTab.BundledDocForLink). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uReadmeTab;

type
  TReadmeLinkTests = class(TTestCase)
  private
    procedure CheckLink(const ALink, AExpectedDoc, AExpectedAnchor: String);
  published
    procedure RelativeLinks;
    procedure CaseIsIgnored;
    procedure AnchorIsSplitOff;
    procedure QueryIsDropped;
    procedure BareAnchorIsNotOurs;
    procedure FileUrls;
    procedure RepoMarkdownMeansBundledHtml;
    procedure OtherSitesAreNotOurs;
    procedure UnknownDocumentsAreNotOurs;
    procedure LocalizedDocNames;
    procedure OrderedListsGetWrittenNumbers;
    procedure OtherListsAreLeftAlone;
  end;

implementation

procedure TReadmeLinkTests.CheckLink(const ALink, AExpectedDoc,
  AExpectedAnchor: String);
var
  sAnchor: String;
begin
  AssertEquals('document for ' + ALink, AExpectedDoc,
    BundledDocForLink(ALink, sAnchor));
  AssertEquals('anchor for ' + ALink, AExpectedAnchor, sAnchor);
end;

procedure TReadmeLinkTests.RelativeLinks;
begin
  CheckLink('README.html', 'README.html', '');
  CheckLink('Privacy_Policy.html', 'Privacy_Policy.html', '');
  CheckLink('README2.html', 'README2.html', '');
  CheckLink('  README2.html  ', 'README2.html', '');
  CheckLink('docs/Privacy_Policy.html', 'Privacy_Policy.html', '');
  CheckLink('docs\Privacy_Policy.html', 'Privacy_Policy.html', '');
end;

procedure TReadmeLinkTests.CaseIsIgnored;
begin
  // The result is the name as the zip has it, whatever the link's case.
  CheckLink('readme.HTML', 'README.html', '');
  CheckLink('PRIVACY_POLICY.html', 'Privacy_Policy.html', '');
end;

procedure TReadmeLinkTests.AnchorIsSplitOff;
begin
  CheckLink('README.html#building', 'README.html', 'building');
  CheckLink('Privacy_Policy.html#', 'Privacy_Policy.html', '');
end;

procedure TReadmeLinkTests.QueryIsDropped;
begin
  CheckLink('README.html?plain=1', 'README.html', '');
  CheckLink('README.html?plain=1#top', 'README.html', 'top');
end;

procedure TReadmeLinkTests.BareAnchorIsNotOurs;
begin
  // A place in the page on show: THtmlViewer scrolls there itself.
  CheckLink('#installation', '', 'installation');
  CheckLink('', '', '');
end;

procedure TReadmeLinkTests.FileUrls;
begin
  CheckLink('file:///home/user/.config/filey/README2.html', 'README2.html',
    '');
  CheckLink('FILE:///C:/filey/Privacy_Policy.html#cookies',
    'Privacy_Policy.html', 'cookies');
  // A drive letter is not a scheme.
  CheckLink('C:\filey\README.html', 'README.html', '');
end;

procedure TReadmeLinkTests.RepoMarkdownMeansBundledHtml;
begin
  // GitHub shows the Markdown original; here that is the .html copy.
  CheckLink(FILEY_REPO_URL + 'blob/master/README2.md', 'README2.html', '');
  CheckLink(FILEY_REPO_URL + 'blob/master/README.md#usage', 'README.html',
    'usage');
  CheckLink(FILEY_REPO_URL + 'blob/master/Privacy_Policy.html',
    'Privacy_Policy.html', '');
end;

procedure TReadmeLinkTests.OtherSitesAreNotOurs;
begin
  CheckLink('https://example.com/README.html', '', '');
  CheckLink('https://github.com/someone/else/blob/master/README.md', '', '');
  CheckLink('mailto:someone@example.com', '', '');
end;

procedure TReadmeLinkTests.UnknownDocumentsAreNotOurs;
begin
  CheckLink('license.txt', '', '');
  CheckLink('README-new-file-names.md', '', '');
  CheckLink('notes.md', '', '');
end;

procedure TReadmeLinkTests.LocalizedDocNames;
begin
  AssertEquals('Privacy_Policy.de.html',
    LocalizedDocName('Privacy_Policy.html', 'de'));
  AssertEquals('Privacy_Policy.pt_BR.html',
    LocalizedDocName('Privacy_Policy.html', 'pt_BR'));
  AssertEquals('README.zh_CN.html', LocalizedDocName('README.html', 'zh_CN'));
  // English is the original.
  AssertEquals('Privacy_Policy.html',
    LocalizedDocName('Privacy_Policy.html', 'en'));
  AssertEquals('Privacy_Policy.html',
    LocalizedDocName('Privacy_Policy.html', ''));
end;

procedure TReadmeLinkTests.OrderedListsGetWrittenNumbers;
const
  LI = '<li style="list-style-type:none">';
begin
  // As pandoc writes them.
  AssertEquals('<ol type="1">' + LineEnding + LI + '1.&nbsp;One</li>' +
    LineEnding + LI + '2.&nbsp;<strong>Two</strong></li>' + LineEnding +
    '</ol>',
    NumberOrderedLists('<ol type="1">' + LineEnding + '<li>One</li>' +
    LineEnding + '<li><strong>Two</strong></li>' + LineEnding + '</ol>'));
  AssertEquals('start', '<ol start="4">' + LI + '4.&nbsp;a</li>' + LI +
    '5.&nbsp;b</li></ol>',
    NumberOrderedLists('<ol start="4"><li>a</li><li>b</li></ol>'));
  // An item's own style keeps its rules, after the marker's.
  AssertEquals('style', '<ol><li style="list-style-type:none;color:red">' +
    '1.&nbsp;a</li></ol>',
    NumberOrderedLists('<ol><li style="color:red">a</li></ol>'));
  // A bullet list inside an item doesn't interrupt the count.
  AssertEquals('nested', '<ol>' + LI + '1.&nbsp;a<ul><li>x</li></ul></li>' +
    LI + '2.&nbsp;b</li></ol>',
    NumberOrderedLists('<ol><li>a<ul><li>x</li></ul></li><li>b</li></ol>'));
end;

procedure TReadmeLinkTests.OtherListsAreLeftAlone;
const
  Plain = '<p>No lists <b>here</b></p>';
  Bullets = '<ul><li>a</li><li>b</li></ul>';
  Letters = '<ol type="a"><li>a</li></ol>';
begin
  AssertEquals(Plain, NumberOrderedLists(Plain));
  AssertEquals(Bullets, NumberOrderedLists(Bullets));
  AssertEquals(Letters, NumberOrderedLists(Letters));
  AssertEquals('', NumberOrderedLists(''));
end;

initialization
  RegisterTest(TReadmeLinkTests);
end.
