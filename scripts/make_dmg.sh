#!/bin/bash
# Builds a drag-to-Applications DMG from build/Panto.app.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build"
if [ "${PANTO_DISTRIBUTION:-0}" = "1" ]; then OUT="$ROOT/build/distribution"; fi
APP="$OUT/Panto.app"
[ -d "$APP" ] || { echo "Build the app first: ./scripts/make_app.sh"; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="$OUT/Panto-$VERSION.dmg"
# Stage outside the project so Spotlight/Launchpad never index a second copy.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

ditto "$APP" "$STAGE/Panto.app"
# Preserve the bundle identity and any notarization ticket.
codesign --verify --deep --strict "$STAGE/Panto.app"
ln -s /Applications "$STAGE/Applications"

cat > "$STAGE/Read me.txt" <<'TXT'
Panto — install
===============

1. Drag Panto.app into the Applications folder.

2. Open Panto. If macOS cannot verify the developer, go to System Settings,
   Privacy & Security, scroll down and click Open Anyway. Then allow Screen
   Recording when prompted.

3. Enable the microphone or camera only when needed.

Source, issues, updates: https://github.com/AbayAtazhan/panto
TXT

rm -f "$DMG"
hdiutil create -volname "Panto" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
echo "▸ dmg: $DMG ($(du -h "$DMG" | cut -f1))"
