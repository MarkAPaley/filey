{ Filey - uHTTPTrust.pas

Copyright (C) 2026 Mark A Paley

This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 2 of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with this program; if not, see <https://www.gnu.org/licenses/old-licenses/gpl-2.0.html>.

See license.txt for an additional permission to combine Filey with OpenSSL.

Report bugs and questions at <https://github.com/MarkAPaley/filey/issues>.
}

{ ==============================================================================
   uHTTPTrust

   Makes Filey's HTTPS connections check the server's certificate.

   TFPHTTPClient doesn't by default (VerifySSLCertificate is False), and
   turning that on alone isn't enough: FPC's OpenSSL handler loads no
   trusted certificates of its own, so every connection would then fail.
   SecureHTTPClient gives it a trust store as well - the system's on Linux,
   a cacert.pem (Mozilla's bundle, as curl ships it) on Windows - and only
   turns checking on when it found one, so a machine without a store keeps
   working as before rather than losing every download.
  ============================================================================== }

unit uHTTPTrust;

{$mode objfpc}{$H+}

interface

uses
  fphttpclient;

// Turns on certificate checking for AClient, if a trust store was found
// (see TrustedCAFile). Call it before the client's first request.
procedure SecureHTTPClient(AClient: TFPHTTPClient);
// The PEM bundle of trusted certificates in use, or '' if none was found -
// then connections are made unchecked, as Filey always did. In order:
// $SSL_CERT_FILE, a cacert.pem next to the executable, one in the folder
// given to SetTrustedCAFolder, then the usual system bundles of the Linux
// and BSD families. Looked up once (again after SetTrustedCAFolder).
function TrustedCAFile: String;
// Where Filey extracts its own cacert.pem (OpPath, on Windows). Call it
// once that file is there, before the first download.
procedure SetTrustedCAFolder(const AFolder: String);

// The User-Agent header every download sends (TSmartHTTP, the Browser
// tab): who is asking, the way programs that aren't browsers say so -
//   Mozilla/5.0 (compatible; filey/3.5.0.0; Windows; +https://github.com/MarkAPaley/filey)
// The "Mozilla/5.0 (compatible; ...)" frame is what sites expect; some
// refuse anything else. It used to be "Mozilla/5.0 (Lazarus; Ubuntu)" on
// every system, which named neither filey nor the real platform. Worked
// out once, at start-up, so threads can share it.
function FileyUserAgent: String;
// FileyUserAgent's text for a given version ('' leaves it out) and system.
function BuildUserAgent(const AVersion, ASystem: String): String;

implementation

uses
  Classes, FileInfo, SysUtils, ssockets, sslsockets, uBaseUtils;

const
  FILEY_HOME_URL = 'https://github.com/MarkAPaley/filey';
  // The platform this build is for (a Windows build under Wine says
  // Windows: that is what is asking).
  {$IF defined(WINDOWS)}
  BUILD_SYSTEM = 'Windows';
  {$ELSEIF defined(LINUX)}
  BUILD_SYSTEM = 'Linux';
  {$ELSEIF defined(DARWIN)}
  BUILD_SYSTEM = 'macOS';
  {$ELSEIF defined(BSD)}
  BUILD_SYSTEM = 'BSD';
  {$ELSE}
  BUILD_SYSTEM = 'Unix';
  {$ENDIF}

type
  // Somewhere for the AfterSocketHandlerCreate method to live: it keeps
  // no state, so one instance serves every client and every thread.
  TTrustSetter = class
    procedure HandlerCreated({%H-}Sender: TObject; AHandler: TSocketHandler);
  end;

var
  FUserAgent: String = '';
  TrustSetter: TTrustSetter = nil;
  FCAFile: String = '';
  FCALookedUp: Boolean = False;
  FCAFolder: String = '';
  CALock: TRTLCriticalSection;

const
  {$IFDEF UNIX}
  SYSTEM_CA_FILES: array[0..5] of String = (
    '/etc/ssl/certs/ca-certificates.crt',               // Debian, Ubuntu, Arch
    '/etc/pki/tls/certs/ca-bundle.crt',                 // Fedora, RHEL
    '/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem', // newer Fedora
    '/etc/ssl/ca-bundle.pem',                           // openSUSE
    '/etc/ssl/cert.pem',                                // Alpine, BSDs, macOS
    '/usr/local/share/certs/ca-root-nss.crt');          // FreeBSD
  {$ENDIF}
  BUNDLED_CA_FILE = 'cacert.pem';

function FindCAFile: String;
var
  s: String;
begin
  Result := GetEnvironmentVariable('SSL_CERT_FILE');
  if (Result <> '') and FileExists(Result) then Exit;
  Result := ExtractFilePath(ParamStr(0)) + BUNDLED_CA_FILE;
  if FileExists(Result) then Exit;
  if FCAFolder <> '' then
  begin
    Result := IncludeTrailingPathDelimiter(FCAFolder) + BUNDLED_CA_FILE;
    if FileExists(Result) then Exit;
  end;
  {$IFDEF UNIX}
  for s in SYSTEM_CA_FILES do
    if FileExists(s) then Exit(s);
  {$ENDIF}
  Result := '';
end;

function TrustedCAFile: String;
begin
  EnterCriticalSection(CALock);
  try
    if not FCALookedUp then
    begin
      FCAFile := FindCAFile;
      FCALookedUp := True;
      if FCAFile = '' then
        DebugLog('uHTTPTrust: no trusted-certificate bundle found - ' +
          'HTTPS certificates are not checked')
      else
        DebugLog('uHTTPTrust: checking HTTPS certificates against ' +
          FCAFile);
    end;
    Result := FCAFile;
  finally
    LeaveCriticalSection(CALock);
  end;
end;

procedure SetTrustedCAFolder(const AFolder: String);
begin
  EnterCriticalSection(CALock);
  try
    FCAFolder := AFolder;
    FCALookedUp := False;
  finally
    LeaveCriticalSection(CALock);
  end;
end;

procedure TTrustSetter.HandlerCreated(Sender: TObject;
  AHandler: TSocketHandler);
begin
  if AHandler is TSSLSocketHandler then
    TSSLSocketHandler(AHandler).CertificateData.CertCA.FileName :=
      TrustedCAFile;
end;

procedure SecureHTTPClient(AClient: TFPHTTPClient);
begin
  if not Assigned(AClient) or (TrustedCAFile = '') then Exit;
  AClient.VerifySSLCertificate := True;
  AClient.AfterSocketHandlerCreate := @TrustSetter.HandlerCreated;
end;

function BuildUserAgent(const AVersion, ASystem: String): String;
begin
  Result := 'Mozilla/5.0 (compatible; filey';
  if AVersion <> '' then Result := Result + '/' + AVersion;
  Result := Result + '; ' + ASystem + '; +' + FILEY_HOME_URL + ')';
end;

function FileyUserAgent: String;
begin
  Result := FUserAgent;
end;

// This executable's version from its version resource, or '' (a build
// without one, such as the test runner).
function OwnVersion: String;
var
  Info: TFileVersionInfo;
begin
  Result := '';
  Info := TFileVersionInfo.Create(nil);
  try
    try
      Info.FileName := ParamStr(0);
      Info.ReadFileInfo;
      Result := Info.VersionStrings.Values['FileVersion'];
      if Result = '' then
        Result := Info.VersionStrings.Values['ProductVersion'];
    except
      Result := '';
    end;
  finally
    Info.Free;
  end;
end;

initialization
  InitCriticalSection(CALock);
  TrustSetter := TTrustSetter.Create;
  FUserAgent := BuildUserAgent(OwnVersion, BUILD_SYSTEM);

finalization
  FreeAndNil(TrustSetter);
  DoneCriticalSection(CALock);

end.
