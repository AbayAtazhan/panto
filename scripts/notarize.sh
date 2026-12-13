#!/bin/bash
# Explicit release step. Requires an existing Developer ID and notarytool profile.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${PANTO_NOTARY_PROFILE:?Set the notarytool keychain profile name}"
[[ "${PANTO_SIGN_ID:-}" == "Developer ID Application:"* ]] || { echo "Set PANTO_SIGN_ID to a Developer ID Application identity."; exit 1; }
./scripts/make_app.sh
APP=build/Panto.app
ZIP=build/Panto.zip
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PANTO_NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"
./scripts/make_dmg.sh
VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
DMG="build/Panto-$VERSION.dmg"
codesign --force --timestamp --sign "$PANTO_SIGN_ID" "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$PANTO_NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
