#!/bin/bash
# Builds Panto.app without Xcode (Command Line Tools are enough).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build"
if [ "${PANTO_DISTRIBUTION:-0}" = "1" ]; then OUT="$ROOT/build/distribution"; fi
mkdir -p "$OUT"
APP="$OUT/Panto.app"
BUILD="$ROOT/.build"
if [ "${PANTO_UPDATES:-0}" = "1" ]; then
    : "${PANTO_UPDATE_KEY:?Set the public EdDSA update key}"
    : "${PANTO_FEED_URL:?Set the signed HTTPS appcast URL}"
    [[ "$PANTO_FEED_URL" == https://* ]] || exit 1
    BUILD="$ROOT/.build/updates"
fi
BIN="$BUILD/release/Panto"

echo "▸ building release binary"
if [ "${PANTO_UNIVERSAL:-0}" = "1" ]; then
    for arch in x86_64 arm64; do
        swift build -c release --package-path "$ROOT" --scratch-path "$BUILD" --triple "$arch-apple-macosx15.0"
    done
else
    swift build -c release --package-path "$ROOT" --scratch-path "$BUILD"
fi

echo "▸ assembling bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [ "${PANTO_UNIVERSAL:-0}" = "1" ]; then
    lipo -create "$BUILD/arm64-apple-macosx/release/Panto" "$BUILD/x86_64-apple-macosx/release/Panto" -output "$APP/Contents/MacOS/Panto"
    lipo "$APP/Contents/MacOS/Panto" -verify_arch arm64 x86_64
else
    cp "$BIN" "$APP/Contents/MacOS/Panto"
fi
cp "$ROOT/LICENSE" "$APP/Contents/Resources/Panto-LICENSE.txt"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp -R "$ROOT"/Resources/*.lproj "$APP/Contents/Resources/"

echo "▸ drawing icon"
"$BIN" --icon "$ROOT/build/icon-1024.png"
ICONSET="$ROOT/build/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
SIZE_SPECS=(
  "16 icon_16x16.png"
  "32 icon_16x16@2x.png"
  "32 icon_32x32.png"
  "64 icon_32x32@2x.png"
  "128 icon_128x128.png"
  "256 icon_128x128@2x.png"
  "256 icon_256x256.png"
  "512 icon_256x256@2x.png"
  "512 icon_512x512.png"
)
for spec in "${SIZE_SPECS[@]}"; do
    set -- $spec
    sips -z "$1" "$1" "$ROOT/build/icon-1024.png" --out "$ICONSET/$2" >/dev/null
done
cp "$ROOT/build/icon-1024.png" "$ICONSET/icon_512x512@2x.png"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "▸ signing"
DEV_KEYCHAIN="$HOME/Library/Keychains/panto-dev.keychain-db"
SIGN_ID="${PANTO_SIGN_ID:-}"
if [ -z "$SIGN_ID" ] && [ -f "$DEV_KEYCHAIN" ] && security find-identity -v -p codesigning "$DEV_KEYCHAIN" 2>/dev/null | grep "Panto Dev" | grep -qv CSSMERR; then
    SIGN_ID="Panto Dev"
    security unlock-keychain -p panto-dev "$DEV_KEYCHAIN" >/dev/null 2>&1 || true
fi
SIGN_ID="${SIGN_ID:--}"
OPTIONS=(--force --sign "$SIGN_ID")
if [ "$SIGN_ID" = "Panto Dev" ]; then
    # codesign only finds identities in keychains on the user's search list.
    KEYCHAINS=()
    while IFS= read -r line; do
        line="${line#*\"}"
        KEYCHAINS+=("${line%\"*}")
    done < <(security list-keychains -d user)
    if [[ " ${KEYCHAINS[*]-} " != *"$DEV_KEYCHAIN"* ]]; then
        security list-keychains -d user -s ${KEYCHAINS[@]+"${KEYCHAINS[@]}"} "$DEV_KEYCHAIN"
    fi
fi
if [[ "$SIGN_ID" == "Developer ID Application:"* ]]; then
    OPTIONS+=(--options runtime --timestamp)
fi
if [ "${PANTO_UPDATES:-0}" = "1" ]; then
    PLIST="$APP/Contents/Info.plist"
    plutil -insert SUFeedURL -string "$PANTO_FEED_URL" "$PLIST"
    plutil -insert SUPublicEDKey -string "$PANTO_UPDATE_KEY" "$PLIST"
    plutil -insert SURequireSignedFeed -bool YES "$PLIST"
    plutil -insert SUEnableAutomaticChecks -bool NO "$PLIST"
    mkdir -p "$APP/Contents/Frameworks"
    cp "$BUILD/artifacts/sparkle/Sparkle/LICENSE" "$APP/Contents/Resources/Sparkle-LICENSE.txt"
    FRAMEWORK="$APP/Contents/Frameworks/Sparkle.framework"
    ditto "$BUILD/release/Sparkle.framework" "$FRAMEWORK"
    if [ "${PANTO_UNIVERSAL:-0}" = "1" ]; then lipo "$FRAMEWORK/Sparkle" -verify_arch arm64 x86_64; fi
    for component in "$FRAMEWORK"/Versions/B/XPCServices/*.xpc "$FRAMEWORK"/Versions/B/Autoupdate "$FRAMEWORK"/Versions/B/Updater.app "$FRAMEWORK"; do
        codesign "${OPTIONS[@]}" "$component"
    done
fi
if [[ "$SIGN_ID" == "Developer ID Application:"* ]]; then
    OPTIONS+=(--entitlements "$ROOT/Resources/Panto.entitlements")
fi
codesign "${OPTIONS[@]}" "$APP"
echo "  identity: $SIGN_ID"

# Never reset the user's privacy permissions during a build.
codesign --verify --deep --strict "$APP"
echo "▸ done: $APP"
