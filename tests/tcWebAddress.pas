{ Filey - tcWebAddress.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

unit tcWebAddress;

{ What the Browser tab's address box makes of what is typed in it
  (uBrowser.NormalizeWebAddress, and CompleteWebAddress for Ctrl+Enter),
  and which pages the tab shows itself (IsEpGuidesAddress). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uBrowser;

type
  TWebAddressTests = class(TTestCase)
  published
    procedure FullAddressesAsTyped;
    procedure DottedNameGetsHttps;
    procedure BareNameIsADotCom;
    procedure NotAnAddress;
    procedure CtrlEnterAddsWwwAndCom;
    procedure CtrlEnterKeepsWhatIsThere;
    procedure CtrlEnterLeavesTheRestAlone;
    procedure EpGuidesPagesAreShown;
    procedure OtherSitesAreNot;
    procedure LookalikeAddressesAreNot;
  end;

implementation

procedure TWebAddressTests.FullAddressesAsTyped;
begin
  AssertEquals('https://epguides.com/Reacher/',
    NormalizeWebAddress('  https://epguides.com/Reacher/ '));
  AssertEquals('http://example.com/',
    NormalizeWebAddress('http://example.com'));
  AssertEquals('https://example.com/?q=1',
    NormalizeWebAddress('https://example.com?q=1'));
  // A name with no dot, typed with its scheme, is left as it is.
  AssertEquals('http://intranet/', NormalizeWebAddress('http://intranet'));
end;

procedure TWebAddressTests.DottedNameGetsHttps;
begin
  AssertEquals('https://epguides.com/Reacher/',
    NormalizeWebAddress('epguides.com/Reacher/'));
  AssertEquals('https://www.bbc.co.uk/',
    NormalizeWebAddress('www.bbc.co.uk'));
end;

procedure TWebAddressTests.BareNameIsADotCom;
begin
  AssertEquals('https://www.epguides.com/', NormalizeWebAddress('epguides'));
  AssertEquals('https://www.epguides.com/Reacher/',
    NormalizeWebAddress('epguides/Reacher/'));
  AssertEquals('https://www.tv-maze.com/?q=1',
    NormalizeWebAddress('tv-maze?q=1'));
  // The dot in the path is not the site name's.
  AssertEquals('https://www.epguides.com/menu/current.shtml',
    NormalizeWebAddress('epguides/menu/current.shtml'));
end;

procedure TWebAddressTests.NotAnAddress;
begin
  AssertEquals('', NormalizeWebAddress(''));
  AssertEquals('', NormalizeWebAddress('   '));
  AssertEquals('', NormalizeWebAddress('the office'));
  AssertEquals('', NormalizeWebAddress('localhost'));
  AssertEquals('', NormalizeWebAddress('nas:8080'));
  AssertEquals('', NormalizeWebAddress('ftp://example.com'));
  AssertEquals('', NormalizeWebAddress('/Reacher/'));
end;

procedure TWebAddressTests.CtrlEnterAddsWwwAndCom;
begin
  AssertEquals('https://www.bbc.com/', CompleteWebAddress('bbc'));
  AssertEquals('https://www.imdb.com/title/', CompleteWebAddress(' imdb/title/'));
  AssertEquals('https://www.imdb.com/', CompleteWebAddress('www.imdb'));
  AssertEquals('https://www.imdb.com/', CompleteWebAddress('imdb.com'));
  AssertEquals('http://www.example.com/', CompleteWebAddress('http://example'));
end;

procedure TWebAddressTests.CtrlEnterKeepsWhatIsThere;
begin
  AssertEquals('https://www.imdb.com/', CompleteWebAddress('www.imdb.com'));
  // Whatever their case.
  AssertEquals('https://WWW.IMDB.COM/x', CompleteWebAddress('WWW.IMDB.COM/x'));
end;

procedure TWebAddressTests.CtrlEnterLeavesTheRestAlone;
begin
  // Nothing to complete: just normalized.
  AssertEquals('', CompleteWebAddress('the office'));
  AssertEquals('', CompleteWebAddress('localhost'));
  AssertEquals('', CompleteWebAddress(''));
  AssertEquals('https://nas:8080/', CompleteWebAddress('https://nas:8080'));
end;

procedure TWebAddressTests.EpGuidesPagesAreShown;
begin
  AssertTrue(IsEpGuidesAddress('https://www.epguides.com/'));
  AssertTrue(IsEpGuidesAddress('https://epguides.com/Reacher/'));
  AssertTrue(IsEpGuidesAddress('http://www.epguides.com/menu/current.shtml'));
  AssertTrue('case', IsEpGuidesAddress('HTTPS://WWW.EPGUIDES.COM/Reacher/'));
  AssertTrue('port', IsEpGuidesAddress('https://www.epguides.com:443/Reacher/'));
  AssertTrue('query', IsEpGuidesAddress('https://epguides.com?x=1'));
  AssertTrue('fragment', IsEpGuidesAddress('https://epguides.com#top'));
  AssertTrue('trailing dot', IsEpGuidesAddress('https://www.epguides.com./'));
  AssertTrue('what Go! makes of "epguides/Reacher"',
    IsEpGuidesAddress(NormalizeWebAddress('epguides/Reacher')));
end;

procedure TWebAddressTests.OtherSitesAreNot;
begin
  AssertFalse(IsEpGuidesAddress('https://www.bbc.com/'));
  AssertFalse(IsEpGuidesAddress(CompleteWebAddress('bbc')));
  AssertFalse(IsEpGuidesAddress('https://www.imdb.com/title/tt9174/'));
  AssertFalse('not a web address', IsEpGuidesAddress('mailto:x@epguides.com'));
  AssertFalse('not a web address', IsEpGuidesAddress('ftp://epguides.com/'));
  AssertFalse('no scheme', IsEpGuidesAddress('epguides.com/Reacher/'));
  AssertFalse('empty', IsEpGuidesAddress(''));
end;

procedure TWebAddressTests.LookalikeAddressesAreNot;
begin
  AssertFalse('longer name', IsEpGuidesAddress('https://notepguides.com/'));
  AssertFalse('as a subdomain', IsEpGuidesAddress('https://epguides.com.evil.net/'));
  AssertFalse('in the path', IsEpGuidesAddress('https://evil.net/epguides.com/'));
  AssertFalse('in the query', IsEpGuidesAddress('https://evil.net?epguides.com'));
  AssertFalse('as a user name',
    IsEpGuidesAddress('https://epguides.com@evil.net/'));
  AssertFalse('as a user name with port',
    IsEpGuidesAddress('https://epguides.com:80@evil.net/'));
  AssertFalse('backslash before an @',
    IsEpGuidesAddress('https://epguides.com\@evil.net/'));
end;

initialization
  RegisterTest(TWebAddressTests);

end.
