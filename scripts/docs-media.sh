#!/bin/sh
# Renders README/website screenshots and videos into docs/media from the real overlay.
# Needs ffmpeg (brew install ffmpeg) and a logged-in desktop session (it opens windows briefly).
set -eu
cd "$(dirname "$0")/.."
OUT="$PWD/docs/media"
mkdir -p "$OUT"

TRACKY_DOCS_MEDIA="$OUT" swift test --filter DocsMediaTests

for frames in "$OUT"/frames-*; do
    name="${frames##*/frames-}"
    ffmpeg -loglevel error -y -framerate 30 -i "$frames/%04d.png" \
        -vf "scale=1240:-2:flags=lanczos,format=yuv420p" -c:v libx264 -crf 22 -preset slow -movflags +faststart \
        "$OUT/$name.mp4"
    cp "$frames/0000.png" "$OUT/$name-poster.png"
    rm -rf "$frames"
done
ls -lh "$OUT"
