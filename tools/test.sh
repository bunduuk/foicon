#!/bin/bash
# Builds Foicon and tests apply, clear, backup and restore on a throwaway folder.
# It never touches your real folders or your real backups.
# Usage: ./tools/test.sh [work-dir]     (default: a new temporary folder)
set -euo pipefail
cd "$(dirname "$0")/.."
./tools/build.sh --no-install >/dev/null
BIN="$PWD/build/Release/Foicon.app/Contents/MacOS/Foicon"
WORK="${1:-$(mktemp -d -t foicon-test)}"
mkdir -p "$WORK"
F="$WORK/Test Folder"
rm -rf "$F" "$WORK/backups"; mkdir -p "$F"
export FOICON_BACKUPS="$WORK/backups"
fo() { "$BIN" --cli "$@"; }
pass=0
check() { if eval "$2"; then pass=$((pass+1)); echo "ok   $1"; else echo "FAIL $1"; exit 1; fi; }
hash_of() { fo status "$F" | sed -n 's/^hash: //p'; }
count_backups() { fo backups "$F" | wc -l | tr -d ' '; }

check "new folder has no custom icon"       '[ "$(fo status "$F" | head -1)" = "custom icon: no" ]'
for p in $(fo presets); do fo render "$p" "$WORK/$p.png" 256 >/dev/null; done
check "every theme renders"                 '[ "$(ls "$WORK"/*.png | wc -l | tr -d " ")" = "$(fo presets | wc -l | tr -d " ")" ]'

fo apply doddy "$F" >/dev/null
check "apply sets a custom icon"            '[ "$(fo status "$F" | head -1)" = "custom icon: yes" ]'
check "Icon\\r file exists"                  '[ -e "$F/Icon"$'"'"'\r'"'"' ]'
check "first apply makes no backup"         '[ "$(count_backups)" = 0 ]'
DODDY=$(hash_of)

fo apply "$WORK/ocean.png" "$F" >/dev/null
OCEAN=$(hash_of)
check "apply from an image file"            '[ "$OCEAN" != "$DODDY" ]'
check "replacing backs up the old icon"     '[ "$(count_backups)" = 1 ]'

fo clear "$F" >/dev/null
check "clear removes the custom icon"       '[ "$(fo status "$F" | head -1)" = "custom icon: no" ]'
check "clear removes Icon\\r"                '[ ! -e "$F/Icon"$'"'"'\r'"'"' ]'
check "clear backs up the icon"             '[ "$(count_backups)" = 2 ]'

fo restore "$F" 0 >/dev/null
check "restore newest brings back ocean"    '[ "$(hash_of)" = "$OCEAN" ] && [ "$(fo status "$F" | head -1)" = "custom icon: yes" ]'
fo restore "$F" 1 >/dev/null
check "restore older brings back doddy"     '[ "$(hash_of)" = "$DODDY" ]'
check "same icon is never backed up twice"  '[ "$(count_backups)" = 2 ]'

# a restore that fails part way must leave the folder with the icon it had, not the default one
for point in stage swap; do
  BEFORE=$(hash_of)
  ! FOICON_TEST_FAIL=$point fo restore "$F" 0 >/dev/null 2>&1
  check "failed restore ($point) keeps the icon" '[ "$(hash_of)" = "$BEFORE" ] && [ "$(fo status "$F" | head -1)" = "custom icon: yes" ] && [ -z "$(ls -A "$F" | grep foicon-icon)" ]'
done

fo clear "$F" >/dev/null
check "cleared again"                       '[ "$(fo status "$F" | head -1)" = "custom icon: no" ]'
check "apps and other packages refused"     '! fo apply doddy "/System/Applications/Calculator.app" 2>/dev/null'

# what Foicon makes of a picture: a small logo at one end of a wide banner with a faint watermark, artwork, a finished icon
cat > "$WORK/fixtures.swift" <<'SWIFT'
import AppKit
func save(_ name: String, _ w: Int, _ h: Int, _ draw: (CGContext) -> Void) {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(c)
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/" + name))
}
save("banner.png", 1500, 500) { c in
    c.setFillColor(red: 1, green: 0.75, blue: 0.3, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 1500, height: 500))
    c.setFillColor(red: 0.92, green: 0.69, blue: 0.29, alpha: 1); c.fillEllipse(in: CGRect(x: 100, y: 20, width: 600, height: 460))
    c.setFillColor(red: 0, green: 0, blue: 0, alpha: 1); c.fill(CGRect(x: 1000, y: 150, width: 12, height: 200)); c.fillEllipse(in: CGRect(x: 1050, y: 170, width: 160, height: 160))
}
save("artwork.png", 900, 500) { c in
    for x in 0..<900 { c.setFillColor(red: CGFloat(x) / 900, green: 0.3, blue: 1 - CGFloat(x) / 900, alpha: 1); c.fill(CGRect(x: x, y: 0, width: 1, height: 500)) }
}
SWIFT
swift "$WORK/fixtures.swift" "$WORK"
check "a logo on a plain banner is lifted off"  '[ "$(fo render "$WORK/banner.png" "$WORK/out-banner.png" 256 | head -1)" = "picture: logo" ]'
check "artwork covers the folder front"         '[ "$(fo render "$WORK/artwork.png" "$WORK/out-artwork.png" 256 | head -1)" = "picture: cover" ]'
check "a finished icon is used as it is"        '[ "$(fo render "$WORK/ocean.png" "$WORK/out-icon.png" 256 | head -1)" = "picture: asIs" ]'
fo render "$WORK/banner.png" "$WORK/out-asis.png" 1024 asIs >/dev/null
check "a wide picture used as it is is square"  '[ "$(sips -g pixelWidth -g pixelHeight "$WORK/out-asis.png" | grep -c ": 1024")" = 2 ]'

PHOTO="/Library/User Pictures/Animals/Penguin.heic"     # comes with macOS
if [ -f "$PHOTO" ]; then
  check "a photo is a photo, not a logo"          '[ "$(fo render "$PHOTO" "$WORK/photo.png" 256 | head -1)" = "picture: cover" ]'
  fo render "$PHOTO" "$WORK/photo-art.png" 256 art night >/dev/null
  check "a photo can become art"                  '! cmp -s "$WORK/photo.png" "$WORK/photo-art.png"'
  for st in torn plain label window stitched stripe polaroid sticker pattern embossed papers stamp ribbon split art; do
    fo render "$PHOTO" "$WORK/style-$st.png" 128 cover night $st >/dev/null
  done
  check "a photo looks different in every style"  '[ "$(md5 -q "$WORK"/style-*.png | sort -u | wc -l | tr -d " ")" = 15 ]'
fi

# Updates: a copy of the app updates itself from a pretend release on disk
mkdir -p "$WORK/up/rel"
ditto "${BIN%/Contents/MacOS/Foicon}" "$WORK/up/Foicon.app"; ditto "${BIN%/Contents/MacOS/Foicon}" "$WORK/up/rel/Foicon.app"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 99.0.0" "$WORK/up/rel/Foicon.app/Contents/Info.plist"
codesign --force --deep -s - "$WORK/up/rel/Foicon.app" 2>/dev/null
ditto -c -k --keepParent "$WORK/up/rel/Foicon.app" "$WORK/up/Foicon-99.0.0.zip"
feed() {   # feed <version> <sha256>: writes the pretend GitHub answer
  printf '{"tag_name":"v%s","html_url":"https://github.com/bunduuk/foicon/releases","assets":[{"name":"Foicon-%s.zip","browser_download_url":"file://%s","digest":"sha256:%s"}]}' \
    "$1" "$1" "$WORK/up/Foicon-99.0.0.zip" "$2" > "$WORK/up/feed.json"
}
up() { FOICON_UPDATE_FEED="file://$WORK/up/feed.json" "$WORK/up/Foicon.app/Contents/MacOS/Foicon" --cli update; }
ver() { /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$WORK/up/Foicon.app/Contents/Info.plist"; }
NOW=$(ver); SUM=$(shasum -a 256 "$WORK/up/Foicon-99.0.0.zip" | cut -d" " -f1)
feed 0.0.1 "$SUM"; up >/dev/null
check "an older release is ignored"             '[ "$(ver)" = "$NOW" ]'
feed 99.0.0 "${SUM//[0-9]/0}"
check "a changed download is refused"           '! up 2>/dev/null && [ "$(ver)" = "$NOW" ]'
feed 99.0.1 "$SUM"; cp "$WORK/up/Foicon-99.0.0.zip" "$WORK/up/Foicon-99.0.1.zip"
check "a download of the wrong version is refused" '! up 2>/dev/null && [ "$(ver)" = "$NOW" ]'
feed 99.0.0 "$SUM"; up >/dev/null
check "Foicon updates itself"                   '[ "$(ver)" = 99.0.0 ] && codesign --verify --deep --strict "$WORK/up/Foicon.app"'

echo "all $pass checks passed (work folder: $WORK)"
