# Third-Party Bundled Binary Versions

Filey bundles or shells out to a small number of third-party binaries.
Most should simply be kept at the latest available version. The
exceptions, and the reasons they're pinned, are documented here so the
reasoning isn't lost to a buried source comment or a forum thread only
one of us remembers finding.

`check-third-party.sh` compares what's in `resources/` with what's newest
upstream (publish-release.sh runs it before every release). A pin made
here must also go in that script's "Deliberate pins" section, or it will
report the pinned file as out of date.

## mkvmerge.exe / mkvpropedit.exe (Windows builds)

**Pinned to: v64.0.0 "Willows" (2021-12-27), 32-bit**

This is deliberate, not neglect. It is the last official mkvtoolnix
release built against Qt5. Every build from v64.0.0.45 onward moved to
Qt6, whose minimum supported Windows version is Windows 10. Those
later builds call Windows-10+-only Win32 APIs unconditionally (e.g.
`kernel32.dll`'s `SetThreadDescription`) and fail to launch at all on
Windows 7 or 8.1, with an "Entry Point Not Found... could not be
located in the dynamic link library" error.

mkvtoolnix's own "Officially supported operating systems and versions"
wiki page only ever describes *current* policy (currently: Windows 10
and newer) - it does not record *when* Windows 7/8.1 support was
actually dropped. That history lives only in the Qt5->Qt6 migration,
confirmed via the version range in community reports (builds between
64.0.0.45 and 67.0.0.1 were the Qt6 transition).

**Before updating either binary:** confirm any replacement build is
still Qt5-era (v64.0.0.44 or earlier), or re-verify Windows 7/8.1
launch compatibility from scratch. A newer official mkvtoolnix release
will work perfectly on Windows 10/11 and silently fail to even start
on Windows 7/8.1.

Both binaries are 32-bit, which runs fine under WOW64 on 64-bit
Windows and keeps compatibility with any remaining 32-bit-only hosts.
Filey shells out to these as external processes (see
`TForm1.ValidateAndDiscoverTools` in `uMain.pas`), so their bitness
is independent of Filey's own build architecture.

## libcrypto-3*.dll / libssl-3*.dll (Windows builds)

**Pinned:** OpenSSL 3.5.10 (LTS, supported until April 2030), built for
Filey with MinGW-w64 from the unmodified, signature-checked source release
(see `BUILD.txt` inside `resources/openssl-3.5.10-win64.zip` and
`-win32.zip`, which also keep the build's `openssl.exe` and LICENSE.txt):
the `-x64` pair for win64, the unsuffixed pair for win32. They depend only
on Windows system DLLs (msvcrt, not a Visual C++ or MinGW runtime).
Extracted from Filey's embedded source zip at first run
(`TForm1.CheckResourceFiles`, `uUtils.EnsureOpenSSLDllsPresent`) and
pre-loaded by full path (`TForm1.ConfigureOpenSSLLibPaths`). Before 3.5.0.0
Filey shipped OpenSSL 1.0.2u (libeay32/ssleay32), end of life since 2019;
3.3.2 was used during 3.5.0.0's development.

To update within the 3.5 series (a drop-in: the DLL names stay the same),
on Ubuntu with `gcc-mingw-w64-x86-64` and `gcc-mingw-w64-i686` installed:
1. Download `openssl-3.5.N.tar.gz` and its `.asc` from
   https://github.com/openssl/openssl/releases and check the signature
   against https://openssl-library.org/source/pubkeys.asc.
2. In one unpacked copy per target:
   `./Configure mingw64 shared no-docs no-tests --cross-compile-prefix=x86_64-w64-mingw32- -static-libgcc`
   (win32: `mingw` and `i686-w64-mingw32-`), then `make && make install_sw`.
3. Strip the DLLs (`x86_64-w64-mingw32-strip --strip-unneeded`), check
   their imports (`objdump -p ... | grep "DLL Name"`), and test HTTPS under
   Wine before replacing the four DLLs in `resources/`.

## cacert.pem (Windows builds)

Mozilla's trusted root certificates as one PEM file, so that HTTPS
certificates can be checked on Windows (`uHTTPTrust`); Linux uses the
system's bundle. From https://curl.se/ca/cacert.pem (Mozilla's list "as
of" 2026-11-05, 118 roots; downloaded 2026-12-02, SHA-256 checked against
cacert.pem.sha256 there). Refresh it with each release from the same place:
`check-third-party.sh` says when Mozilla's list has changed. (Ubuntu's
`ca-certificates` package lags behind it: on 2026-12-02 it had 112 roots.)

## ffprobe.exe (Windows builds)

**Bundled: FFmpeg 9.1, 32-bit, built for Filey** (2026-12-02) with
MinGW-w64 from the unmodified, signature-checked source release. See
`BUILD.txt` in `resources/ffmpeg-9.1-win32.zip`, which also keeps the
source tarball and its signature: LGPL 2.1+ asks that the exact source
stay available. It is 14 MB, against 50 MB for the general-purpose
4.2.1 (2019, GPL) build it replaced. It is a cut-down ffprobe: every
demuxer, parser and decoder, but no encoders, muxers, filters, devices,
networking, hardware acceleration, assembly or external libraries.

**Why build it rather than download one:** the big Windows FFmpeg build
sites (gyan.dev, BtbN) offer only 64-bit builds now, and the one maintained
32-bit build (`defisym/FFmpeg-Builds-Win32`, FFmpeg 7.1) imports Windows 8+
functions (`GetSystemTimePreciseAsFileTime`, `WaitOnAddress`) and the
Universal C Runtime despite saying "Windows 7", so it won't load there.
This build imports only KERNEL32, msvcrt, bcrypt and SHELL32 functions
Windows Vista already has. (Windows XP lacks some of those, such as SRW
locks and `bcrypt.dll`: so did 4.2.1.)

To update (on Ubuntu with `gcc-mingw-w64-i686` installed):
1. Download `ffmpeg-N.tar.xz` and its `.asc` from https://ffmpeg.org/releases/
   and check the signature against https://ffmpeg.org/ffmpeg-devel.asc.
2. In the unpacked source, run the `./configure` line from `BUILD.txt`
   (keep `-D_WIN32_WINNT=0x0601` and `--disable-autodetect`; never
   `--enable-small`, which empties codec long names such as "SubRip
   subtitle" that filey looks for), then `make`.
3. Check its imports
   (`i686-w64-mingw32-objdump -p ffprobe.exe | grep "DLL Name"` and the
   functions under them) for anything Windows 8+, such as
   `GetSystemTimePreciseAsFileTime`, `WaitOnAddress`, `CreateFile2`,
   `SetThreadDescription`, or `api-ms-win-*` DLLs.
4. Under Wine, compare
   `ffprobe -v quiet -show_format -show_streams` on sample files against
   the old copy: `codec_type`, `codec_name`, `codec_long_name`, `height`,
   `channels` and the `TAG:language`/`TAG:title` lines are what filey reads.
