{ Filey - tcWebAddress.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

unit tcWebAddress;

{ What the Browser tab's address box makes of what is typed in it
  (uBrowser.NormalizeWebAddress, and CompleteWebAddress for Ctrl+Enter). }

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

initialization
  RegisterTest(TWebAddressTests);

end.
