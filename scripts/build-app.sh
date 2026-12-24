#!/bin/sh
# Builds a release Trackpad2.app, Trackpad2.zip and Trackpad2.dmg into ./dist.
#
# Signing, in order of preference:
#   SIGN_P12 + SIGN_P12_PASSWORD  a .p12 code-signing certificate (what CI uses). Imported into a temporary keychain.
#   SIGN_IDENTITY                 an identity already in your keychain.
#   neither                       ad-hoc. macOS then asks for permissions again after every rebuild.
# Signing every release with the same certificate keeps the app's identity stable,
# so Accessibility, Screen Recording and Automation stay granted across updates.
set -eu
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.0.0-dev}"
APP="dist/Trackpad2.app"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Trackpad2"

rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Trackpad2"
cp Resources/Trackpad2.icns "$APP/Contents/Resources/Trackpad2.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>app.trackpad2.Trackpad2</string>
    <key>CFBundleName</key><string>Trackpad2</string>
    <key>CFBundleDisplayName</key><string>Trackpad2</string>
    <key>CFBundleExecutable</key><string>Trackpad2</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>Trackpad2</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Trackpad2 reads and switches your browser tabs, and controls Music and Spotify, from the trackpad pad.</string>
</dict>
</plist>
PLIST

IDENTITY="${SIGN_IDENTITY:--}"
KEYCHAIN=""
if [ -n "${SIGN_P12:-}" ]; then
    KEYCHAIN="$(mktemp -d)/tracky-signing.keychain-db"
    KEYCHAIN_PASSWORD="$(openssl rand -hex 16)"
    security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
    security set-keychain-settings -lut 900 "$KEYCHAIN"
    security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
    security import "$SIGN_P12" -k "$KEYCHAIN" -P "$SIGN_P12_PASSWORD" -T /usr/bin/codesign >/dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
    # codesign only finds identities in keychains on the search list, so add ours (and restore the list on exit).
    OLD_KEYCHAINS="$(security list-keychains -d user | tr -d '"')"
    # shellcheck disable=SC2086
    security list-keychains -d user -s "$KEYCHAIN" $OLD_KEYCHAINS
    # shellcheck disable=SC2086
    trap 'security list-keychains -d user -s $OLD_KEYCHAINS; security delete-keychain "$KEYCHAIN" 2>/dev/null || true' EXIT
    # A self-signed certificate is not trusted, so find it by hash instead of `find-identity -v`.
    IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | awk '/\)/ {print $2; exit}')"
    if [ -z "$IDENTITY" ]; then
        echo "error: no code-signing identity found in $SIGN_P12" >&2
        security find-identity "$KEYCHAIN" >&2
        exit 1
    fi
    echo "Signing with $IDENTITY"
fi

codesign --force --options runtime --timestamp=none \
    --entitlements Resources/Trackpad2.entitlements \
    ${KEYCHAIN:+--keychain "$KEYCHAIN"} \
    --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
codesign -d -r- "$APP" 2>&1 | sed -n 's/^designated => /Designated requirement: /p'

ditto -c -k --keepParent "$APP" dist/Trackpad2.zip
hdiutil create -quiet -volname Trackpad2 -srcfolder "$APP" -ov -format UDZO dist/Trackpad2.dmg
echo "Built $APP, dist/Trackpad2.zip, dist/Trackpad2.dmg ($VERSION)"
