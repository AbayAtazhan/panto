#!/bin/bash
# Package a universal macOS build with a signed Sparkle feed. No upload.
set -euo pipefail
cd "$(dirname "$0")/.."
export PANTO_DISTRIBUTION=1 PANTO_UNIVERSAL=1 PANTO_UPDATES=1
export PANTO_FEED_URL="https://github.com/AbayAtazhan/panto/releases/latest/download/appcast.xml"
account=app.panto.recorder
bin="$PWD/.build/updates/artifacts/sparkle/Sparkle/bin"
if [ ! -x "$bin/generate_keys" ]; then swift package --scratch-path .build/updates resolve; fi
key=$("$bin/generate_keys" --account "$account" -p)
[ -n "$key" ] || { echo "Missing Panto signing key in the login Keychain."; exit 1; }
export PANTO_UPDATE_KEY="$key"
./scripts/make_app.sh
# macOS ties Screen Recording access to this requirement. An ad-hoc signature
# changes with every build, so each update would silently break the permission.
./scripts/check_signing.sh build/distribution/Panto.app
./scripts/make_dmg.sh
out="$PWD/build/distribution"
app="$out/Panto.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
build=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
minOS=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
dir="$out/v$version"
mkdir -p "$dir"
cp "$out/Panto-$version.dmg" "$dir/Panto.dmg"
ditto -c -k --keepParent "$app" "$dir/Panto.zip"
cd "$dir"
signature=$("$bin/sign_update" --account "$account" -p Panto.zip)
"$bin/sign_update" --account "$account" --verify Panto.zip "$signature"
length=$(stat -f %z Panto.zip)
cat >appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Panto</title>
    <item>
      <title>Panto $version</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minOS</sparkle:minimumSystemVersion>
      <link>https://github.com/AbayAtazhan/panto/releases/tag/v$version</link>
      <enclosure url="https://github.com/AbayAtazhan/panto/releases/download/v$version/Panto.zip" length="$length" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
"$bin/sign_update" --account "$account" appcast.xml
"$bin/sign_update" --account "$account" --verify appcast.xml
shasum -a 256 Panto.dmg Panto.zip appcast.xml > SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt
echo "$dir"
