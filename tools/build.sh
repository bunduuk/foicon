#!/bin/bash
# Builds Foicon without opening Xcode, installs it in /Applications and launches it.
# Usage: ./tools/build.sh             build, install, launch
#        ./tools/build.sh --no-install build only, into build/Release/Foicon.app
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/genproj.py >/dev/null
xcodebuild -project foicon.xcodeproj -target foicon -configuration Release \
  SYMROOT="$PWD/build" CODE_SIGN_IDENTITY="-" CODE_SIGNING_ALLOWED=YES build | tail -n 25
APP="$PWD/build/Release/Foicon.app"
[ -d "$APP" ] || { echo "Build failed: Foicon.app was not produced"; exit 1; }
if [ "${1:-}" = "--no-install" ]; then
  echo "Built $APP"
  exit 0
fi
osascript -e 'tell application "Foicon" to quit' 2>/dev/null || true
sleep 1
rm -rf /Applications/Foicon.app
cp -R "$APP" /Applications/Foicon.app
rm -rf "$PWD/build"      # keep only the installed copy, so macOS never opens a second one
xattr -dr com.apple.quarantine /Applications/Foicon.app 2>/dev/null || true
open /Applications/Foicon.app
echo "Foicon is installed in /Applications and running."
