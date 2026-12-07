#!/bin/bash
#
# publish-release.sh -- publishes a filey release on GitHub: creates the
# tag v<version> on the commit you have checked out, and a GitHub Release
# for it with the release files attached as downloads. The tag is then
# also pushed to origin's other push URLs, such as GitLab.
#
# Run it after bundleme.sh, once the files are in src/releases/ and the
# commit the release was built from is pushed:
#
#   bash src/publish-release.sh                 # the newest version in releases/
#   bash src/publish-release.sh 3.5.0.0         # a given version
#   bash src/publish-release.sh --draft         # a draft, to check on GitHub first
#   bash src/publish-release.sh --dry-run       # check everything, publish nothing
#
# Options:
#   --notes FILE   the release notes (Markdown). Without it,
#                  releases/filey-<version>-notes.md is used if it exists;
#                  otherwise the Release gets a one-line note you can edit
#                  on GitHub afterwards.
#   --title TEXT   the Release's title (default: "filey <version>").
#   --draft        make it a draft: nothing is public until you press
#                  "Publish release" on GitHub. A draft creates its tag only
#                  when it is published.
#   --dry-run      do every check and show what would be published, but
#                  create nothing.
#
# What is published: exactly the files listed in
# releases/filey-<version>-SHA256SUMS.txt (written by bundleme.sh: the
# AppImage, the win64 and win32 zips and the MSIX), each AppImage's .zsync
# (which AppImageUpdate finds through the AppImage's update information),
# the SHA256SUMS file itself, and src/filey-src.zip (made by Zip Sources).
# That last one isn't in the repository: anyone building filey from a
# clone downloads it from the latest Release (filey.lpi embeds it, and it
# carries the bundled Windows tools), always under the same name, so
#   https://github.com/<owner>/<repo>/releases/latest/download/filey-src.zip
# keeps working. The setup .exe installers in releases/ are never
# published: the Windows builds are shipped inside the zips.
#
# It stops, without publishing anything, if:
#   * a listed file is missing, or doesn't match its checksum;
#   * src/filey-src.zip is missing, or was made for another version (the
#     copy of filey.lpi inside it says which);
#   * an .exe would be published;
#   * the tag or the Release already exists (a published version's tag is
#     never moved: it must match the files people downloaded);
#   * the commit checked out isn't on GitHub yet (push it first).
# It warns, and asks, if there are uncommitted changes: the files may then
# have been built from sources that aren't in the commit being tagged.
# It also runs check-third-party.sh and shows its report: a bundled
# OpenSSL, ffprobe or cacert.pem with a newer version out is a warning,
# not a stop - the release files are already built, so updating means
# rebuilding them first. Likewise sync-lcl-translations.sh --check, for
# the LCL translations Filey embeds (stale after a Lazarus upgrade).
# And it always lists what it is about to publish and waits for you to
# type the tag (v<version>): anything else, a "y" included, cancels.
#
# Needs gh (GitHub's command-line tool), logged in: gh auth login.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RELEASES="$SCRIPT_DIR/releases"

VERSION=""
NOTES=""
TITLE=""
DRAFT=0
DRY_RUN=0

die() { echo "publish-release: $*" >&2; exit 1; }
warn() { echo "publish-release: warning: $*" >&2; }

while [ $# -gt 0 ]; do
  case "$1" in
    --notes) [ $# -ge 2 ] || die "--notes needs a file"; NOTES="$2"; shift 2 ;;
    --title) [ $# -ge 2 ] || die "--title needs a text"; TITLE="$2"; shift 2 ;;
    --draft) DRAFT=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option $1 (see --help)" ;;
    *) [ -z "$VERSION" ] || die "only one version, please"; VERSION="$1"; shift ;;
  esac
done

command -v gh >/dev/null || die "gh is not installed (https://cli.github.com/)"
[ -d "$RELEASES" ] || die "no releases folder: $RELEASES"
cd "$SCRIPT_DIR"

# --- Which version -----------------------------------------------------------
if [ -z "$VERSION" ]; then
  VERSION="$(ls "$RELEASES" | sed -n 's/^filey-\(.*\)-SHA256SUMS\.txt$/\1/p' |
    sort -V | tail -1)"
  [ -n "$VERSION" ] || die "no filey-<version>-SHA256SUMS.txt in $RELEASES - run bundleme.sh first"
fi
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || die "not a version number: $VERSION"
TAG="v$VERSION"
[ -n "$TITLE" ] || TITLE="filey $VERSION"
SUMS="filey-$VERSION-SHA256SUMS.txt"
[ -f "$RELEASES/$SUMS" ] || die "no $SUMS in $RELEASES - run bundleme.sh first"

# --- Which files -------------------------------------------------------------
ASSETS=()
while read -r _ name; do
  [ -n "${name:-}" ] || continue
  name="${name#\*}" # sha256sum's binary-mode marker
  case "$name" in
    */*) die "$SUMS names a file outside releases/: $name" ;;
    *.exe|*.EXE) die "$SUMS lists an .exe ($name): installers are never published" ;;
  esac
  [ -f "$RELEASES/$name" ] || die "listed in $SUMS but missing: $name"
  ASSETS+=("$name")
  if [[ "$name" == *.AppImage ]]; then
    if [ -f "$RELEASES/$name.zsync" ]; then
      ASSETS+=("$name.zsync")
    else
      warn "no $name.zsync: AppImageUpdate won't find updates in this release"
    fi
  fi
done < "$RELEASES/$SUMS"
[ ${#ASSETS[@]} -gt 0 ] || die "$SUMS lists no files"
ASSETS+=("$SUMS")

# filey-src.zip: from src/, not releases/, and checked against the version.
SRC_ZIP="$SCRIPT_DIR/filey-src.zip"
[ -f "$SRC_ZIP" ] || die "no filey-src.zip in $SCRIPT_DIR - run Zip Sources in filey"
command -v unzip >/dev/null || die "unzip is needed to check filey-src.zip"
ZIP_LPI="$(unzip -p "$SRC_ZIP" filey.lpi 2>/dev/null)" ||
  die "filey-src.zip has no filey.lpi - run Zip Sources again"
lpi_nr() { echo "$ZIP_LPI" | sed -n "s/.*<$1 Value=\"\([0-9]*\)\".*/\1/p" | head -1; }
ZIP_VERSION="$(lpi_nr MajorVersionNr).$(lpi_nr MinorVersionNr)"
WANT_VERSION="$(echo "$VERSION" | cut -d. -f1-2)"
[ "$ZIP_VERSION" = "$WANT_VERSION" ] ||
  die "filey-src.zip is for version $ZIP_VERSION, not $VERSION - run Zip Sources again"

echo "Checking checksums..."
(cd "$RELEASES" && sha256sum --quiet -c "$SUMS") ||
  die "a file doesn't match $SUMS - rebuild with bundleme.sh"

# --- Release notes -----------------------------------------------------------
if [ -z "$NOTES" ] && [ -f "$RELEASES/filey-$VERSION-notes.md" ]; then
  NOTES="$RELEASES/filey-$VERSION-notes.md"
fi
if [ -n "$NOTES" ]; then
  [ -f "$NOTES" ] || die "no such notes file: $NOTES"
  NOTES_ARGS=(--notes-file "$NOTES")
else
  NOTES_ARGS=(--notes "filey $VERSION.")
fi

# --- Which repository and commit ---------------------------------------------
ORIGIN_URL="$(git remote get-url origin)"
REPO="$(echo "$ORIGIN_URL" |
  sed -E 's#^(https://github\.com/|git@github\.com:)##; s#\.git$##; s#/$##')"
[[ "$REPO" =~ ^[^/]+/[^/]+$ ]] || die "origin isn't a GitHub repository: $ORIGIN_URL"
COMMIT="$(git rev-parse HEAD)"

echo "Checking GitHub..."
git fetch --quiet origin || die "couldn't reach origin ($ORIGIN_URL)"
if [ -z "$(git branch -r --contains "$COMMIT" | grep '^ *origin/' || true)" ]; then
  die "commit ${COMMIT:0:7} isn't on GitHub yet - push it first"
fi
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null ||
   [ -n "$(git ls-remote --tags origin "refs/tags/$TAG")" ]; then
  die "tag $TAG already exists - a published version is never re-tagged"
fi
if gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  die "a Release $TAG already exists on $REPO"
fi

DIRTY="$(git status --porcelain --untracked-files=no)"

# --- Bundled third-party files -----------------------------------------------
THIRD_PARTY=0
if [ -f "$SCRIPT_DIR/check-third-party.sh" ]; then
  echo
  bash "$SCRIPT_DIR/check-third-party.sh" || THIRD_PARTY=$?
fi
LCL_TRANSLATIONS=0
if [ -f "$SCRIPT_DIR/sync-lcl-translations.sh" ]; then
  echo
  bash "$SCRIPT_DIR/sync-lcl-translations.sh" --check || LCL_TRANSLATIONS=$?
fi

# --- Confirm -----------------------------------------------------------------
echo
echo "Repository: $REPO"
echo "Tag:        $TAG, on commit ${COMMIT:0:7} ($(git log -1 --format=%s "$COMMIT"))"
echo "Title:      $TITLE"
echo "Notes:      ${NOTES:-(one line - edit on GitHub afterwards)}"
[ $DRAFT -eq 1 ] && echo "Draft:      yes - publish it on GitHub when it looks right"
echo "Files:"
for f in "${ASSETS[@]}"; do
  printf '  %-45s %8s\n' "$f" "$(du -h "$RELEASES/$f" | cut -f1)"
done
printf '  %-45s %8s  (from src/, made %s)\n' "filey-src.zip" \
  "$(du -h "$SRC_ZIP" | cut -f1)" "$(date -r "$SRC_ZIP" '+%Y-%m-%d %H:%M')"
if [ -n "$DIRTY" ]; then
  echo
  warn "there are uncommitted changes; files built from them won't match commit ${COMMIT:0:7}:"
  echo "$DIRTY" | sed 's/^/    /' | head -20
fi
case $THIRD_PARTY in
  0) ;;
  1) echo; warn "a bundled third-party file is out of date (see the report above); to update it, rebuild the release files first" ;;
  *) echo; warn "some bundled third-party files couldn't be checked (see the report above)" ;;
esac
[ $LCL_TRANSLATIONS -eq 0 ] || {
  echo; warn "the embedded LCL translations don't match this Lazarus (see above); sync them and rebuild first"
}
echo

if [ $DRY_RUN -eq 1 ]; then
  echo "Dry run: nothing published."
  exit 0
fi

# Typing the tag, not just "y": a reflex can't publish, and it makes you
# read the version (the newest in releases/ unless you named one).
read -r -p "Type $TAG to publish these $((${#ASSETS[@]} + 1)) files on $REPO (anything else cancels): " answer
[ "$answer" = "$TAG" ] || { echo "Nothing published."; exit 1; }

# --- Publish -----------------------------------------------------------------
DRAFT_ARGS=()
[ $DRAFT -eq 1 ] && DRAFT_ARGS=(--draft)
PATHS=()
for f in "${ASSETS[@]}"; do PATHS+=("$RELEASES/$f"); done
PATHS+=("$SRC_ZIP")

# --target takes the full commit id. gh creates the tag on GitHub; it is
# fetched afterwards so the local repository has it too, and pushed to
# origin's other push URLs (GitLab), which a tag made on GitHub never
# reaches. The Release is out by then, so a failed push only warns.
gh release create "$TAG" "${PATHS[@]}" -R "$REPO" --target "$COMMIT" \
  --title "$TITLE" "${NOTES_ARGS[@]}" "${DRAFT_ARGS[@]}"
if [ $DRAFT -eq 0 ] && git fetch --quiet origin "refs/tags/$TAG:refs/tags/$TAG"; then
  while IFS= read -r url; do
    case "$url" in *github.com[/:]*) continue ;; esac
    echo "Pushing $TAG to $url"
    git push --quiet "$url" "refs/tags/$TAG" ||
      warn "could not push $TAG to $url; push it later with: git push $url refs/tags/$TAG"
  done < <(git remote get-url --push --all origin)
fi

echo
echo "Done: https://github.com/$REPO/releases/tag/$TAG"
[ $DRAFT -eq 1 ] && echo "(A draft: open https://github.com/$REPO/releases to review and publish it.)"
exit 0
