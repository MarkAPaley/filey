{ Filey - tcHTTPTrust.pas

Copyright (C) 2026–2027 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.
}

unit tcHTTPTrust;

{ Which trusted-certificate bundle HTTPS checks use (uHTTPTrust). Offline:
  nothing here connects anywhere. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, fphttpclient, uHTTPTrust;

type
  THTTPTrustTests = class(TTestCase)
  protected
    procedure TearDown; override;
  published
    procedure BundleInGivenFolderIsUsed;
    procedure ClientChecksWhenABundleIsFound;
    procedure UserAgentNamesFileyAndSystem;
    procedure UserAgentWithoutVersion;
    procedure UserAgentInUse;
  end;

implementation

procedure THTTPTrustTests.TearDown;
begin
  SetTrustedCAFolder('');
end;

procedure THTTPTrustTests.BundleInGivenFolderIsUsed;
var
  sDir, sFile: String;
  SL: TStringList;
begin
  // $SSL_CERT_FILE and a cacert.pem beside the executable come first.
  if (GetEnvironmentVariable('SSL_CERT_FILE') <> '') or
    FileExists(ExtractFilePath(ParamStr(0)) + 'cacert.pem') then
    Ignore('SSL_CERT_FILE is set, or a cacert.pem is beside the tests');
  sDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'fileytests-ca-' + IntToStr(GetProcessID);
  ForceDirectories(sDir);
  sFile := sDir + PathDelim + 'cacert.pem';
  SL := TStringList.Create;
  try
    SL.Add('-----BEGIN CERTIFICATE-----');
    SL.SaveToFile(sFile);
  finally
    SL.Free;
  end;
  try
    SetTrustedCAFolder(sDir);
    AssertEquals(sFile, TrustedCAFile);
  finally
    DeleteFile(sFile);
    RemoveDir(sDir);
  end;
end;

procedure THTTPTrustTests.ClientChecksWhenABundleIsFound;
var
  Client: TFPHTTPClient;
begin
  Client := TFPHTTPClient.Create(nil);
  try
    SecureHTTPClient(Client);
    AssertEquals('checks exactly when a bundle was found',
      TrustedCAFile <> '', Client.VerifySSLCertificate);
  finally
    Client.Free;
  end;
end;


procedure THTTPTrustTests.UserAgentNamesFileyAndSystem;
begin
  AssertEquals('Mozilla/5.0 (compatible; filey/3.5.0.0; Windows; ' +
    '+https://github.com/MarkAPaley/filey)',
    BuildUserAgent('3.5.0.0', 'Windows'));
end;

procedure THTTPTrustTests.UserAgentWithoutVersion;
begin
  AssertEquals('Mozilla/5.0 (compatible; filey; Linux; ' +
    '+https://github.com/MarkAPaley/filey)', BuildUserAgent('', 'Linux'));
end;

procedure THTTPTrustTests.UserAgentInUse;
begin
  // Worked out at start-up; this runner has no version resource.
  AssertTrue(FileyUserAgent,
    Pos('Mozilla/5.0 (compatible; filey', FileyUserAgent) = 1);
  {$IFDEF LINUX}
  AssertTrue('says Linux: ' + FileyUserAgent,
    Pos('; Linux; +https://', FileyUserAgent) > 0);
  {$ENDIF}
end;

initialization
  RegisterTest(THTTPTrustTests);

end.
