#!/usr/bin/env bash
# make-readme2.sh - make README2.html from README2.md
#
# README2.html is one file, with its pictures embedded. README2.md shows its
# animations as GIFs, because GitHub doesn't play MP4 files from the
# repository; here each one is converted to MP4, about a third of the size,
# and embedded as a video. README2.md and the GIFs are not changed.
#
# Needs pandoc and ffmpeg (sudo apt install pandoc ffmpeg).
# Usage: ./make-readme2.sh

set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

for tool in pandoc ffmpeg; do
  command -v "$tool" >/dev/null || { echo "$tool is not installed." >&2; exit 1; }
done

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# The animations: lines holding only ![ ](./screenshots/NAME.gif)
gif_line='^!\[[^]]*\]\(\./screenshots/([^)/]+)\.gif\)[[:space:]]*$'

convert() {
  echo "Converting $1.gif"
  # Even width and height, and yuv420p: H.264 as every browser plays it.
  ffmpeg -nostdin -loglevel error -y -threads 2 -i "screenshots/$1.gif" \
    -vf "fps=10,pad=ceil(iw/2)*2:ceil(ih/2)*2" -c:v libx264 -crf 26 \
    -preset medium -tune animation -pix_fmt yuv420p -movflags +faststart \
    -an "$tmp/$1.mp4"
}
export -f convert
export tmp
sed -nE "s|$gif_line|\1|p" README2.md | sort -u | tr '\n' '\0' |
  xargs -0 -r -P 4 -I{} bash -euc 'convert "$1"' _ {}

sed -E "s|$gif_line|<p><video controls autoplay loop muted playsinline src=\"$tmp/\1.mp4\"></video></p>|" \
  README2.md > "$tmp/README2.md"
echo '<style>video{max-width: 100%; height: auto;}</style>' > "$tmp/head.html"

# Newer pandocs renamed --self-contained.
if pandoc --help | grep -q -- --embed-resources; then
  embed=(--embed-resources --standalone)
else
  embed=(--self-contained)
fi
pandoc "${embed[@]}" --metadata pagetitle=README2 -H "$tmp/head.html" \
  "$tmp/README2.md" -o "$tmp/README2.html"

# A picture pandoc couldn't find is only a warning to it.
if grep -qE 'src="[^"]{0,300}\.(mp4|gif|png)"' "$tmp/README2.html"; then
  echo "Some pictures were not embedded; README2.html is unchanged." >&2
  exit 1
fi
cat "$tmp/README2.html" > README2.html
echo "README2.html: $(du -h --apparent-size README2.html | cut -f1)"
