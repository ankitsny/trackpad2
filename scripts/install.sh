#!/bin/sh
# Installs or updates Trackpad2 from the latest GitHub release.
#   curl -fsSL https://raw.githubusercontent.com/ankitsny/trackpad2/main/scripts/install.sh | sh
# Every release is signed with the same certificate, so updating keeps the permissions you already granted.
set -eu

REPO="ankitsny/trackpad2"
DEST="/Applications"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading the latest Trackpad2…"
curl -fsSL -o "$TMP/Trackpad2.zip" "https://github.com/$REPO/releases/latest/download/Trackpad2.zip"
ditto -x -k "$TMP/Trackpad2.zip" "$TMP"

# Quit the running copy before replacing it (this app was called Tracky before 0.1.1; same bundle ID).
if pgrep -xq Trackpad2 || pgrep -xq Tracky; then
    osascript -e 'tell application id "app.tracky.Tracky" to quit' >/dev/null 2>&1 || pkill -x Trackpad2 || pkill -x Tracky || true
    sleep 1
fi

rm -rf "$DEST/Trackpad2.app" "$DEST/Tracky.app"
mv "$TMP/Trackpad2.app" "$DEST/Trackpad2.app"
echo "Installed $DEST/Trackpad2.app"
open "$DEST/Trackpad2.app"
