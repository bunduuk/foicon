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

## Install

1. Download the latest `Foicon-x.y.z.zip` from [Releases](https://github.com/bunduuk/foicon/releases/latest) and open it.
2. Drag **Foicon** into your **Applications** folder.
3. Open it. Foicon isn't notarised by Apple, so macOS will block it the first time. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

If macOS still refuses, run `xattr -dr com.apple.quarantine /Applications/Foicon.app` in Terminal.

Needs macOS 13 or later. Cutting the subject out of photos works best on macOS 14 or later. On macOS 13 it only works for people.

## Updates

Foicon looks for a new version on GitHub when it opens, and every 6 hours while it's open. It downloads the update in the background, checks it against the fingerprint GitHub publishes, and installs it when you quit or press **Restart to update**. To turn this off, use **Update Automatically** in the Foicon menu.

## Privacy

Your folders and pictures never leave your Mac. Foicon has no account and no tracking. It only goes online to look for updates on GitHub. Backups are kept in `~/Library/Application Support/foicon/Backups/`.

## Build it

You need Xcode.

```
git clone https://github.com/bunduuk/foicon.git
cd foicon
./tools/build.sh      # builds, installs to /Applications and opens Foicon
./tools/test.sh       # runs the checks on a temporary folder
./tools/package.sh    # makes the zip for a release
```

## Licence

MIT, see [LICENSE](LICENSE).
