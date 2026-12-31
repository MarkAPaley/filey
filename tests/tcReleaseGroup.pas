{ Filey - tcReleaseGroup.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcReleaseGroup;

{ Release-group guessing and the mkvpropedit tags XML (uReleaseGroup). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, uReleaseGroup;

type
  TReleaseGroupTests = class(TTestCase)
  published
    procedure DashGroup;
    procedure LeadingBracketGroup;
    procedure NoGroup;
    procedure XmlEscaping;
    procedure TagsXmlCarriesGroup;
  end;

implementation

procedure TReleaseGroupTests.DashGroup;
begin
  AssertEquals('KILLERS',
    GuessReleaseGroup('Show.Name.S02E03.720p.HDTV.x264-KILLERS.mkv'));
  AssertEquals('NTb',
    GuessReleaseGroup('Show.Name.S01E01.1080p.WEB-DL.DDP5.1.H.264-NTb.mkv'));
end;

procedure TReleaseGroupTests.LeadingBracketGroup;
begin
  AssertEquals('HorribleSubs',
    GuessReleaseGroup('[HorribleSubs] Show - 05 [720p].mkv'));
end;

procedure TReleaseGroupTests.NoGroup;
begin
  AssertEquals('', GuessReleaseGroup('Game of Thrones S01E01 Winter Is Coming.mkv'));
  AssertEquals('', GuessReleaseGroup('Breaking.Bad.s02e01.720p.mkv'));
  AssertEquals('', GuessReleaseGroup(''));
end;

procedure TReleaseGroupTests.XmlEscaping;
begin
  AssertEquals('a&amp;b&lt;c&gt;&quot;d&apos;e', XmlEscape('a&b<c>"d''e'));
  AssertEquals('plain', XmlEscape('plain'));
end;

procedure TReleaseGroupTests.TagsXmlCarriesGroup;
var
  s: String;
begin
  s := BuildReleaseGroupTagsXml('A&B');
  AssertTrue('escaped group in XML: ' + s, Pos('A&amp;B', s) > 0);
  AssertTrue('is XML: ' + s, Pos('<?xml', s) = 1);
end;

initialization
  RegisterTest(TReleaseGroupTests);

end.
