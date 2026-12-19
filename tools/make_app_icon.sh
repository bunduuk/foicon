#!/bin/bash
# Draws Foicon's own app icon (a folder with a fan of paint swatches): the Icon Composer artwork used on
# macOS 26 (light and dark tiles) and the Assets.xcassets PNGs. Needs a build first.
# Usage: ./tools/build.sh --no-install && ./tools/make_app_icon.sh && ./tools/build.sh
set -euo pipefail
cd "$(dirname "$0")/.."
BIN="$PWD/build/Release/Foicon.app/Contents/MacOS/Foicon"
SET=Assets.xcassets/AppIcon.appiconset
"$BIN" --cli appicon "$SET/icon_1024.png" 1024 >/dev/null
for s in 16 32 64 128 256 512; do sips -z $s $s "$SET/icon_1024.png" --out "$SET/icon_$s.png" >/dev/null; done
echo "App icon written to $SET"
# the Icon Composer artwork: same drawing without the tile; macOS 26 draws a light or dark tile behind it
"$BIN" --cli appicon IconComposer/Foicon.icon/Assets/artwork.png 1024 --no-tile >/dev/null
echo "Icon Composer artwork written to IconComposer/Foicon.icon/Assets/artwork.png"
