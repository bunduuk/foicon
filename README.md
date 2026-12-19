# Foicon

A Mac app that gives any folder its own icon. Pick a ready-made one, design your own, or use a picture.

<p align="center">
  <img src="docs/gallery.png" width="720" alt="The Foicon gallery of ready-made folder icons">
</p>
<p align="center">
  <img src="docs/design.png" width="720" alt="Designing a folder icon">
</p>

## What it does

- **Ready-made icons:** 49 of them, for everyday folders, work and study, personal things, fun and travel.
- **Design your own:** 15 folder styles (Torn, Plain, Label, Window, Stitched, Stripe, Polaroid, Sticker, Pattern, Embossed, Papers, Stamp, Ribbon, Split and Art), 10 colour schemes or your own colours, and a symbol, emoji, short text or picture on the front. Add decorations such as stars, confetti or snow.
- **Use your own picture:** Foicon lifts a logo onto a matching folder, or centres a photo on the front. It can also turn a photo into an illustration.
- **Backups:** a folder's old custom icon is saved before it's replaced or cleared, so you can restore it later.

<p align="center">
  <img src="docs/icons.png" width="720" alt="A selection of the folder icons">
</p>

## Privacy

Everything happens on your Mac. Foicon has no account and no tracking, and it doesn't use the internet. Backups are kept in `~/Library/Application Support/foicon/Backups/`.

## Build it

There's no ready-made download yet. You need macOS 13 or later and Xcode.

```
git clone https://github.com/bunduuk/foicon.git
cd foicon
./tools/build.sh      # builds, installs to /Applications and opens Foicon
./tools/test.sh       # runs the checks on a temporary folder
```

Cutting the subject out of photos works best on macOS 14 or later. On macOS 13 it only works for people.

Foicon isn't signed or notarised by Apple. If macOS blocks it, run `xattr -dr com.apple.quarantine /Applications/Foicon.app`.

## Licence

MIT, see [LICENSE](LICENSE).
