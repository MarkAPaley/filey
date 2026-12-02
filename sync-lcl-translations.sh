#!/bin/bash
#
# sync-lcl-translations.sh -- copies Lazarus' own translations of the LCL's
# strings (lcl/languages/lclstrconsts.<lang>.po: the "OK", "Cancel", "Yes"
# of dialogs and buttons, and the LCL's error messages) into
# src/languages/, for every language Filey is translated into.
#
# Filey embeds these files (filey.lpi lists them as resources), so the
# copies must be the ones of the Lazarus Filey is built with: an upgrade
# can add, change or retire LCL strings, and a stale copy leaves the new
# ones in English. Run it after each Lazarus upgrade, then rebuild.
# publish-release.sh runs it with --check before a release.
#
#   bash src/sync-lcl-translations.sh            # copy what differs
#   bash src/sync-lcl-translations.sh --check    # report only
#
# Options:
#   --check         change nothing; exit 1 if any copy differs from Lazarus'
#   --lazarus DIR   the Lazarus folder (default: $LAZARUS_DIR, else
#                   ~/fpcupdeluxe/fpcupdeluxe/lazarus)
#
# The languages are the ones with a languages/filey.<lang>.po, so a
# language added to Filey is picked up by itself.
#
# Exit status: 0 up to date (or brought up to date), 1 --check found a
# stale copy, 2 something is missing.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$SCRIPT_DIR/languages"
LAZARUS="${LAZARUS_DIR:-$HOME/fpcupdeluxe/fpcupdeluxe/lazarus}"
CHECK=0

die() { echo "sync-lcl-translations: $*" >&2; exit 2; }

while [ $# -gt 0 ]; do
  case "$1" in
    --check) CHECK=1; shift ;;
    --lazarus) [ $# -ge 2 ] || die "--lazarus needs a folder"; LAZARUS="$2"; shift 2 ;;
    -h|--help) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument $1 (see --help)" ;;
  esac
done

SRC="$LAZARUS/lcl/languages"
[ -d "$SRC" ] || die "no $SRC - is Lazarus elsewhere? Use --lazarus DIR"
[ -d "$DEST" ] || die "no $DEST"

LANGS=()
for f in "$DEST"/filey.*.po; do
  [ -e "$f" ] || continue
  l="${f##*/filey.}"
  LANGS+=("${l%.po}")
done
[ ${#LANGS[@]} -gt 0 ] || die "no languages/filey.<lang>.po files"

missing=0
stale=0
copied=0
for l in "${LANGS[@]}"; do
  name="lclstrconsts.$l.po"
  if [ ! -f "$SRC/$name" ]; then
    echo "  $name: Lazarus has no translation for '$l'"
    missing=$((missing + 1))
    continue
  fi
  if cmp -s "$SRC/$name" "$DEST/$name"; then
    continue
  fi
  if [ $CHECK -eq 1 ]; then
    if [ -f "$DEST/$name" ]; then
      echo "  $name: differs from Lazarus' copy"
    else
      echo "  $name: not in languages/ yet"
    fi
    stale=$((stale + 1))
  else
    [ -f "$DEST/$name" ] || echo "  $name: new - add it to filey.lpi's resources too"
    cp "$SRC/$name" "$DEST/$name" || die "couldn't copy $name"
    echo "  $name: updated"
    copied=$((copied + 1))
  fi
done

LAZ_VER="$(sed -n "s/.*laz_version *= *'\([^']*\)'.*/\1/p" \
  "$LAZARUS/components/lazutils/lazversion.pas" 2>/dev/null | head -1)"
FROM="Lazarus ${LAZ_VER:-?} ($LAZARUS)"

if [ $CHECK -eq 1 ]; then
  if [ $stale -eq 0 ]; then
    echo "LCL translations: all ${#LANGS[@]} match $FROM."
  else
    echo "LCL translations: $stale of ${#LANGS[@]} differ from $FROM -"
    echo "  run: bash $SCRIPT_DIR/sync-lcl-translations.sh, then rebuild."
    exit 1
  fi
elif [ $copied -eq 0 ]; then
  echo "LCL translations: all ${#LANGS[@]} already match $FROM."
else
  echo "LCL translations: $copied of ${#LANGS[@]} updated from $FROM - rebuild filey to embed them."
fi
[ $missing -eq 0 ] || exit 2
exit 0
