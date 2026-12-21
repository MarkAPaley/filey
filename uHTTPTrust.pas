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

   It also brings OpenSSL itself up (InitOpenSSL, TryInitOpenSSL,
   PreloadOpenSSLLibs): every HTTPS path in Filey - the shows and episode
   downloads, the EpGuides scrape, the Browser tab, TSmartHTTP - goes
   through these, so the DLL extraction, the one retry and the Wine
   work-around are in one place.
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

// Brings OpenSSL up for this process before the first HTTPS request:
// makes sure the OpenSSL DLLs are there (uBaseUtils.EnsureOpenSSLDlls, on
// Windows), then calls InitSSLInterface. If that fails with "Could not
// initialize OpenSSL" and the DLLs could be put in place, it tries once
// more; any other failure, or a second one, is raised. InitSSLInterface
// returns at once when OpenSSL is already up, so calling this before every
// download costs nothing. Call it on the main thread, before any download
// thread uses OpenSSL.
procedure InitOpenSSL;
// InitOpenSSL, but a failure is logged (as ACaller's) and gives False
// instead of an exception.
function TryInitOpenSSL(const ACaller: String): Boolean;
// Windows only (does nothing elsewhere): loads libcrypto, then libssl,
// from these full paths, before FPC's openssl unit loads them by name.
// Call it once the DLLs have been extracted, before the first InitOpenSSL.
procedure PreloadOpenSSLLibs(const ACryptoPath, ASSLPath: String);

implementation

uses
  Classes, {$IFDEF WINDOWS}DynLibs,{$ENDIF} FileInfo, openssl, SysUtils,
  ssockets, sslsockets, uBaseUtils;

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

procedure TTrustSetter.HandlerCreated(Sender: TObject;
  AHandler: TSocketHandler);
begin
  if AHandler is TSSLSocketHandler then
    TSSLSocketHandler(AHandler).CertificateData.CertCA.FileName :=
      TrustedCAFile;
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

procedure SecureHTTPClient(AClient: TFPHTTPClient);
begin
  if not Assigned(AClient) or (TrustedCAFile = '') then Exit;
  AClient.VerifySSLCertificate := True;
  AClient.AfterSocketHandlerCreate := @TrustSetter.HandlerCreated;
end;

procedure InitOpenSSL;
begin
  EnsureOpenSSLDlls;
  try
    InitSSLInterface;
  except
    on E: Exception do
      if UTF8ContainsText(E.Message, 'Could not initialize OpenSSL') and
        EnsureOpenSSLDlls then
        InitSSLInterface // retry once, now that the DLLs are in place
      else
        raise;
  end;
end;

function TryInitOpenSSL(const ACaller: String): Boolean;
begin
  try
    InitOpenSSL;
    Result := True;
  except
    on E: Exception do
    begin
      LogError(ACaller + ': InitSSLInterface failed', E);
      Result := False;
    end;
  end;
end;

// InitSSLInterface (called lazily, the first time SSL is actually needed)
// ultimately loads the OpenSSL DLLs via a bare-filename LoadLibrary call.
// On native Windows the default search order (app directory, then system
// directories, then PATH) reliably finds the extracted DLLs that way.
// Under Wine, that same bare-name search can instead resolve to a
// Wine-builtin placeholder DLL of the same name before it ever considers
// the folder they were extracted to, causing InitSSLInterface to fail with
// "Could not initialize OpenSSL library" even though a working copy exists
// on disk right next to the .exe.

// The fix doesn't touch any of openssl.pas's internal DLL-name variables
// or arrays directly, since their exact names, types, and array bounds
// have changed across FPC versions (see FPC bug #37137) and hard-coding
// today's shape would just as easily break on a different FPC release.
// Instead this relies on ordinary Windows/Wine loader behaviour: once a
// DLL has been loaded into the process by its absolute path, the loader
// registers it under its own base file name (e.g. "libcrypto-3-x64.dll")
// in the process's module table. Any later bare-name LoadLibrary of it
// call - including the one buried inside InitSSLInterface - resolves to
// that already-loaded module instead of repeating a fresh on-disk/registry
// search, and simply increments its reference count. So as long as this
// runs before InitSSLInterface's own first call, it transparently wins
// the race without needing to know anything about openssl.pas's current
// internals.

// Order matters here: libcrypto (the crypto/util library) must be loaded
// before libssl (the SSL library), which depends on it.
procedure PreloadOpenSSLLibs(const ACryptoPath, ASSLPath: String);
{$IFDEF WINDOWS}
  procedure Preload(const AName, APath: String);
  var
    aHandle: TLibHandle;
    LLastError: DWord;
  begin
    DebugLog('PreloadOpenSSLLibs: ' + AName + '=' + APath + ' exists=' +
      BoolToStr(FileExists(APath), True));
    if not FileExists(APath) then Exit;
    aHandle := DynLibs.LoadLibrary(APath);
    if aHandle = DynLibs.NilHandle then
    begin
      // Capture immediately - nothing else runs between the failed
      // LoadLibrary and this read that could reset the process-wide
      // last-error value.
      LLastError := GetLastOSError;
      LogError('Could not pre-load ' + APath);
      DebugLog('PreloadOpenSSLLibs: LoadLibrary(' + AName + ') failed. ' +
        'Reason: ' + SysErrorMessage(LLastError) + ' (Code ' +
        IntToStr(LLastError) + ')');
    end
    else
      DebugLog('PreloadOpenSSLLibs: ' + AName + ' loaded OK, handle=' +
        IntToStr(PtrUInt(aHandle)));
  end;

begin
  DebugLog('Enter PreloadOpenSSLLibs');
  Preload('libcrypto', ACryptoPath);
  Preload('libssl', ASSLPath);
  DebugLog('Exit PreloadOpenSSLLibs');
end;
{$ELSE}
begin
end;
{$ENDIF}

initialization
  InitCriticalSection(CALock);
  TrustSetter := TTrustSetter.Create;
  FUserAgent := BuildUserAgent(OwnVersion, BUILD_SYSTEM);

finalization
  FreeAndNil(TrustSetter);
  DoneCriticalSection(CALock);

end.
