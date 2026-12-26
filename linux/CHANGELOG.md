# Changelog of the Linux app

What changed for users, newest first. Versions follow [Semantic Versioning](https://semver.org/) and are tagged `linux-vX.Y.Z`. The macOS app has [its own versions](../macos/CHANGELOG.md).

## [Unreleased]

### Added

- Web pages on your computer (`.html`) open in the browser of the collection, not only links to websites. If you use link routing already, turn web links off and on again once. An editor that you chose for these files keeps them.

### Changed

- New settings with the most important things first. Click a collection, a display or an app, and its options appear right below.
- The *Switcher* page shows the switcher with your own apps, and what an option does before you choose it.
- You choose the browser and the editor for links together with the apps of a collection.
- Apps that are *Only in search* are in no other place anymore. A new place for a hidden app shows it again.
- A link belongs to the collection that you see, even if you got there without this app.
- Links that open together stay together in one browser.
- A link to an extension of your editor, for example for a sign-in, now asks instead of only failing, and opens in the editor that it was made for.

### Fixed

- The app works on older versions of Plasma 6, for example on 6.3 in Debian 13. There it used to start without ever opening the switcher.
- The switcher also opens the first time without a graphics card, for example in a virtual machine.
- Links no longer get lost: not while the screen is locked or the app starts, updates or ends, not if many arrive at once, and not if you do something else before the browser is ready.
- If a browser or editor fails right after its start, the link opens in the app that you used before.
- Links to files with a space in their name open in the editor.
- With several displays, a link belongs to the one with the keyboard focus, even if the window there is not in the task bar.
- The icon preview in the settings is exactly as large as the icons in the switcher.
- The settings scroll to the control that you reach with the Tab key.

## [0.2.0] - 2026-12-23

### Added

- Install with one line in a terminal, without root. The program is in `~/.local/bin` now. An older installation moves there by itself, with all settings.
- Automatic updates. They are off until you turn them on.
- Letters and numbers also work while Meta is still held after Meta+Tab.
- **Reassign** next to a shortcut takes the key over from KDE. If the shortcuts are off, the settings say so on the first page.

### Changed

- The app is a single program and needs neither Qt nor KDE libraries, so it no longer depends on the newest Fedora. The older Qt interface is gone.
- Names of apps in the other collections are easier to read.
- Activity is stored in `~/.local/state/desktop-collections`, apart from the settings.

### Fixed

- With the keyboard, *Remove collection* asks before it removes one. Collections can be selected and renamed, and the focus stays in place when you change the page.
- Keys that you change in the KDE settings stay after a restart.
- The switcher opens while a link is still waiting for the browser to start.
- Settings that you change quickly one after the other are all applied.
- Web links with characters that join others, as in Persian, open.
- Links go back to your previous apps even if the settings folder was deleted.
- If your `kde-mimeapps.list` is a link into another folder, turning on links keeps it that way.

### Security

- Links that read files or run scripts (`file`, `javascript`, `data`, `blob`) are always refused. The check for editor links covers all editors based on VS Code.
- Every release contains the licenses of all its parts.

## [0.1.0] - 2026-12-13

The first version, for KDE Plasma on Wayland.

- Collections: named virtual desktops with their apps, with shortcuts to switch between them.
- A switcher for the apps of the current collection and its neighbors, with search, Quick Access, Search Only and hidden apps, and colors for windows that are in the wrong place. Keys move a window to its desktop or show it on all of them.
- Virtual desktops that are created and removed along with the collections, also for each display on its own.
- Links open in the browser or editor of the current collection.
- Shortcuts that you can change, with a warning if KDE uses a key already.
- Activity counts that stay on the computer and can size the icons.
