#!/bin/bash
# Builds Foicon and makes dist/Foicon-<version>.zip, the file a GitHub release needs.
# The app updates itself from that file, so keep its name, and tag the release v<version>.
set -euo pipefail
cd "$(dirname "$0")/.."
./tools/build.sh --no-install
APP="build/Release/Foicon.app"
codesign --verify --deep --strict "$APP"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
[ -f "docs/release-notes-$VERSION.md" ] || { echo "Write docs/release-notes-$VERSION.md first."; exit 1; }
mkdir -p dist
rm -f "dist/Foicon-$VERSION.zip"
ditto -c -k --keepParent "$APP" "dist/Foicon-$VERSION.zip"
echo "Made dist/Foicon-$VERSION.zip ($(lipo -archs "$APP/Contents/MacOS/Foicon"))"
