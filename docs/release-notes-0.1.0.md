# Foicon 0.1.0

The first release. Foicon gives any folder on your Mac its own icon.

## What's in it

- **49 ready-made icons** for everyday folders, work and study, personal things, fun and travel.
- **Design your own:** 15 folder styles, 10 colour schemes or your own colours, and a symbol, emoji, short text or picture on the front. Add decorations such as stars, confetti or snow.
- **Use your own picture:** a logo is lifted onto a matching folder, and a photo is centred on the front or turned into an illustration.
- **Backups:** a folder's old custom icon is saved before it's changed, so you can restore it.
- **Automatic updates:** Foicon looks for new versions on GitHub, downloads them in the background and updates when you quit or restart it. You can turn this off in the Foicon menu.

## Install

1. Download `Foicon-0.1.0.zip` below and open it.
2. Drag **Foicon** into your **Applications** folder. It can only update itself from there.
3. Open it. Foicon isn't notarised by Apple, so macOS will block it the first time. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

If macOS still refuses, run this in Terminal:

```
xattr -dr com.apple.quarantine /Applications/Foicon.app
```

## Good to know

- Needs macOS 13 or later.
- Cutting the subject out of a photo works best on macOS 14 or later. On macOS 13 it only works for people.
- Apps and other packages can't be given an icon, only folders.
