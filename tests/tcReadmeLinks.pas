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

initialization
  RegisterTest(TReadmeLinkTests);
end.
