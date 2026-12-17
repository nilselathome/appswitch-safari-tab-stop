# TabStop

A tiny background helper for macOS: while **Safari** is the frontmost app,
⌘-Tab shows a switcher listing Safari's tabs (front window), then your other apps.
In every other app, ⌘-Tab is untouched and goes to the normal macOS App Switcher.

No Dock icon, no menu bar item, no settings. Quit it and everything is back to stock.

## Keys (while Safari is in front)

| Key | Action |
| --- | --- |
| ⌘-Tab | open the switcher / next item |
| ⌘-⇧-Tab | previous item |
| ← → ↑ ↓ | move selection |
| release ⌘ or Return | go to the selected tab / app |
| Esc | cancel |

The selection starts on the tab to the right of the current one, so a quick
⌘-Tab acts like ⌃-Tab. Apps are listed most recently used first.

## Build and run

```bash
./build.sh
open build/TabStop.app
```

On first run macOS asks for two permissions:

1. **Accessibility** (System Settings → Privacy & Security → Accessibility): turn on TabStop.
   It starts working within a couple of seconds, without a restart.
2. **Automation → Safari**: asked the first time you press ⌘-Tab in Safari.

If the build is ad-hoc signed (no developer certificate found), macOS forgets the
Accessibility grant after each rebuild: remove TabStop from the list and add it again.
Set `SIGN_IDENTITY` to pick a specific signing identity.

On first launch TabStop adds itself to System Settings → General → Login Items,
so it starts automatically. Remove it there to stop that; it won't re-add itself.
Login Items points at `build/TabStop.app`, so keep the app where it is
(rebuilding in place is fine).

To quit: `pkill TabStop` (or Activity Monitor).
