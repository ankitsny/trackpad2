#!/bin/sh
# Installs or updates Tracky from the latest GitHub release.
#   curl -fsSL https://raw.githubusercontent.com/ankitsny/tracky/main/scripts/install.sh | sh
# Every release is signed with the same certificate, so updating keeps the permissions you already granted.
set -eu

REPO="ankitsny/tracky"
DEST="/Applications"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading the latest Tracky…"
curl -fsSL -o "$TMP/Tracky.zip" "https://github.com/$REPO/releases/latest/download/Tracky.zip"
ditto -x -k "$TMP/Tracky.zip" "$TMP"

# Quit the running copy before replacing it.
if pgrep -xq Tracky; then
    osascript -e 'tell application id "app.tracky.Tracky" to quit' >/dev/null 2>&1 || pkill -x Tracky || true
    sleep 1
fi

rm -rf "$DEST/Tracky.app"
mv "$TMP/Tracky.app" "$DEST/Tracky.app"
echo "Installed $DEST/Tracky.app"
open "$DEST/Tracky.app"
