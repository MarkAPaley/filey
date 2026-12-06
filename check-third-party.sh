#!/bin/bash
#
# check-third-party.sh -- are the third-party files Filey bundles for
# Windows (src/resources/) still current? Run before a release;
# publish-release.sh runs it for you. It only reports: nothing is
# downloaded into resources/ or changed.
#
#   bash src/check-third-party.sh
#
# What it checks, against what is newest upstream right now:
#   * OpenSSL (libcrypto/libssl): the newest release in the SAME series
#     (3.5.x for 3.5.10) - a drop-in update. A newer series is mentioned,
#     but staying on a long-term-support series is deliberate.
#   * ffprobe.exe: the newest FFmpeg release.
#   * mkvmerge.exe / mkvpropedit.exe: pinned on purpose (see the pins below and
#     THIRD_PARTY_VERSIONS.md); it says so, and warns only if the bundled
#     version isn't the pinned one.
#   * cacert.pem: compared with Mozilla's current root certificates, as
#     curl publishes them (https://curl.se/ca/cacert.pem): how many roots
#     have been added or removed since.
# Versions are read from the files themselves, not run, so no Wine is
# needed.
#
# Exit status: 0 everything current, 1 something worth a look, 2 something
# couldn't be checked (no network, an unreadable file).
#
# Needs: git, curl, strings (binutils), python3.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RES="$SCRIPT_DIR/resources"

# --- Deliberate pins ---------------------------------------------------------
# A component listed here is meant to stay at this version; see
# THIRD_PARTY_VERSIONS.md for why before changing one.
MKVTOOLNIX_PIN="64.0.0"
MKVTOOLNIX_PIN_WHY="last Qt5 build; later ones won't start on Windows 7/8.1"

STATUS=0
note() { # worst status wins
  [ "$1" -gt "$STATUS" ] && STATUS=$1
  return 0
}

# Newest version among a repository's tags. $1 URL, $2 tag glob, $3 sed
# expression turning a tag into a version ('' for no match).
newest_tag() {
  git ls-remote --tags --refs "$1" "$2" 2>/dev/null |
    sed -n "s#.*refs/tags/##; $3" | sort -V | tail -1
}

row() { printf '  %-12s %-10s %-32s %s\n' "$1" "$2" "$3" "$4"; }

echo "Third-party files bundled for Windows ($RES):"

# --- OpenSSL -----------------------------------------------------------------
ossl_have=""
[ -f "$RES/libcrypto-3-x64.dll" ] &&
  ossl_have="$(strings -n 8 "$RES/libcrypto-3-x64.dll" |
    sed -n 's/^OpenSSL \(3\.[0-9][0-9]*\.[0-9][0-9]*\) .*/\1/p' | head -1)"
if [ -z "$ossl_have" ]; then
  row OpenSSL "?" "" "can't read the version of libcrypto-3-x64.dll"
  note 2
else
  series="${ossl_have%.*}"
  [ -f "$RES/libcrypto-3.dll" ] &&
    ossl32="$(strings -n 8 "$RES/libcrypto-3.dll" |
      sed -n 's/^OpenSSL \(3\.[0-9][0-9]*\.[0-9][0-9]*\) .*/\1/p' | head -1)"
  ossl_all="$(git ls-remote --tags --refs https://github.com/openssl/openssl 'refs/tags/openssl-*' 2>/dev/null |
    sed -n 's#.*refs/tags/openssl-\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)$#\1#p')"
  if [ -z "$ossl_all" ]; then
    row OpenSSL "$ossl_have" "" "couldn't reach github.com/openssl"
    note 2
  else
    ossl_new="$(echo "$ossl_all" | grep "^${series//./\\.}\." | sort -V | tail -1)"
    ossl_top="$(echo "$ossl_all" | sort -V | tail -1)"
    if [ "$ossl_new" = "$ossl_have" ]; then
      row OpenSSL "$ossl_have" "newest $series.x: $ossl_new" "up to date"
    else
      row OpenSSL "$ossl_have" "newest $series.x: $ossl_new" "UPDATE (a drop-in: see THIRD_PARTY_VERSIONS.md)"
      note 1
    fi
    [ "${ossl_top%.*}" != "$series" ] &&
      echo "               (newest series overall: $ossl_top - only worth it if it is a long-term-support one)"
  fi
  if [ -n "${ossl32:-}" ] && [ "$ossl32" != "$ossl_have" ]; then
    echo "               WARNING: the 32-bit DLLs are $ossl32, the 64-bit ones $ossl_have"
    note 1
  fi
fi

# --- ffprobe -----------------------------------------------------------------
ff_have=""
[ -f "$RES/ffprobe.exe" ] &&
  ff_have="$(strings -n 8 "$RES/ffprobe.exe" |
    sed -n 's/^FFmpeg version \([0-9][0-9.]*\).*/\1/p' | head -1)"
if [ -z "$ff_have" ]; then
  row ffprobe "?" "" "can't read the version of ffprobe.exe"
  note 2
else
  ff_new="$(newest_tag https://github.com/FFmpeg/FFmpeg 'refs/tags/n*' \
    's#^n\([0-9][0-9]*\.[0-9][0-9]*\(\.[0-9][0-9]*\)\{0,1\}\)$#\1#p')"
  if [ -z "$ff_new" ]; then
    row ffprobe "$ff_have" "" "couldn't reach github.com/FFmpeg"
    note 2
  elif [ "$(printf '%s\n%s\n' "$ff_have" "$ff_new" | sort -V | tail -1)" = "$ff_have" ]; then
    row ffprobe "$ff_have" "newest FFmpeg: $ff_new" "up to date"
  else
    row ffprobe "$ff_have" "newest FFmpeg: $ff_new" "NEWER AVAILABLE"
    note 1
  fi
fi

# --- mkvtoolnix --------------------------------------------------------------
for exe in mkvmerge mkvpropedit; do
  mkv_have=""
  [ -f "$RES/$exe.exe" ] &&
    # mkvtoolnix keeps its version, release name and "v{0} ('{1}')" format
    # string on three consecutive lines; the other x.y.z strings inside are
    # its libraries' (zlib, ...).
    mkv_have="$(strings -n 4 "$RES/$exe.exe" |
      grep -B2 -F "v{0} ('{1}')" | grep -m1 -E '^[0-9]+\.[0-9]+\.[0-9]+$')"
  if [ -z "$mkv_have" ]; then
    row "$exe" "?" "" "can't read the version of $exe.exe"
    note 2
  elif [ "$mkv_have" = "$MKVTOOLNIX_PIN" ]; then
    row "$exe" "$mkv_have" "pinned at $MKVTOOLNIX_PIN" "ok: $MKVTOOLNIX_PIN_WHY"
  else
    row "$exe" "$mkv_have" "pinned at $MKVTOOLNIX_PIN" "WARNING: not the pinned version"
    note 1
  fi
done

# --- cacert.pem --------------------------------------------------------------
if [ ! -f "$RES/cacert.pem" ]; then
  row cacert.pem "?" "" "missing"
  note 2
else
  tmp="$(mktemp)"
  if ! curl -sSfL --max-time 30 -o "$tmp" https://curl.se/ca/cacert.pem; then
    row cacert.pem "" "" "couldn't download Mozilla's current list from curl.se"
    note 2
  else
    # Compares the certificates themselves (their base64 bodies), not the
    # files: the comments around them differ between sources.
    read -r have_n now_n added removed mozdate < <(python3 - "$RES/cacert.pem" "$tmp" <<'EOF'
import re, sys
def certs(path):
    text = open(path, encoding="utf-8", errors="replace").read()
    return {re.sub(r"\s+", "", m) for m in re.findall(
        r"-----BEGIN CERTIFICATE-----(.*?)-----END CERTIFICATE-----", text, re.S)}
have, now = certs(sys.argv[1]), certs(sys.argv[2])
m = re.search(r"as of: (.*)", open(sys.argv[2], encoding="utf-8", errors="replace").read())
date = re.sub(r"\s+", "_", m.group(1).strip()) if m else "?"
print(len(have), len(now), len(now - have), len(have - now), date)
EOF
)
    if [ "$added" = 0 ] && [ "$removed" = 0 ]; then
      row cacert.pem "$have_n roots" "Mozilla ${mozdate//_/ }" "up to date"
    else
      row cacert.pem "$have_n roots" "Mozilla ${mozdate//_/ }: $now_n" "REFRESH: $added added, $removed removed since"
      echo "               (curl -o /mnt/d-drive/data/delphi/filey/main/src/resources/cacert.pem  https://curl.se/ca/cacert.pem)"
      note 1
    fi
  fi
  rm -f "$tmp"
fi

echo
case $STATUS in
  0) echo "Everything is current." ;;
  1) echo "Something above is worth a look before releasing." ;;
  *) echo "Some checks couldn't be made (see above)." ;;
esac
exit $STATUS
