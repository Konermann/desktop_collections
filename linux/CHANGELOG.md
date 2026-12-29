# Changelog of the Linux app

What changed for users, newest first. Versions follow [Semantic Versioning](https://semver.org/) and are tagged `linux-vX.Y.Z`. The macOS app has [its own versions](../macos/CHANGELOG.md).

## [Unreleased]

### Added

- A welcome window asks once what the app may do: use shortcuts, start at login, open links, remember which apps you open, and install updates. Nothing changes before you choose *Continue*. If you used the app before, it does not appear.
- The *Shortcuts* page draws your keyboard with its own letters. Point at a shortcut to see its keys, or hold some keys to see what they do.
- The *Activity* page shows when you used which apps, by day, hour and app, and from which app you went on to which. Click anything in a chart to filter all others. For this, the app remembers the hour, the collection and the app before, for a year at most and only on this computer. What it counted before stays.
- *Diagnostics* has sliders for how fast and how strong each kind of animation in the settings is.
- Browsers and file managers have a window of their own in each collection. You can turn it off for each app.
- *Forget...* in the menu of an app removes it from all collections, the links and the statistics. **Factory Reset** deletes everything and shows the welcome window again.
- Web pages on your computer (`.html`) open in the browser of the collection, not only links to websites. If you use link routing already, turn web links off and on again once. An editor that you chose for these files keeps them.

### Changed

- The app looks like the one for the Mac, with the same switcher and the same settings.
- The *Collections* page shows collections as bubbles with their apps. Drag an app into another bubble to move it, or hold Ctrl to keep it in both. Bubbles overlap where they share apps, and stay connected if you pull them apart. Quick Access, *Only in search* and hidden apps are bubbles too, and the small switcher above follows every change.
- Arrange the bubbles as you like: drag them, throw them, push others aside, or move them with Alt and the arrow keys. They stay where you leave them, and Ctrl+Z takes it back. The order in the switcher only changes with *Move Up* and *Move Down* in the menu of a collection.
- Open apps that are in no collection no longer land in the first one. They wait in a row of their own above it, *Not sorted yet*. Go up to it and click its title to sort them.
- The *Switcher* page asks one question for each option, with moving pictures as answers. The small switcher at the top shows the difference with your own apps, and its text stays large enough to read.
- A page of its own for desktops, and the browser and the editor of each collection are on the *Links* page.
- The settings react to the pointer: the highlight slides from row to row, and what you can click leans toward it a little. Every movement starts and ends softly. While a page scrolls, or if your system asks for less motion, all of this rests.
- With a mouse wheel, the settings glide instead of jumping from step to step.
- The switcher uses words instead of codes like *M1 D2*: a window is on *Desktop 2*, *In Study* or *From Personal*, and the title of a collection says *Desktops 1 and 4*. Its number is a gray badge before the name.
- The smaller rows of the switcher only show icons and names. The names are larger, and the whole switcher is a little lower.
- The app needs less memory in the background. Some seconds after the switcher or the settings have closed, what they needed is free again.
- The switcher knows which windows are on all desktops. You no longer have to set this.
- The app asks before it adds or removes a desktop for the first time. On the first start, each desktop becomes a collection, and no desktop is added.
- Icons are as large as on the Mac. Sizes that you changed stay.
- If you start for the first time, the file manager is in Quick Access. The calculator, the calendar, notes and System Settings are only in search.
- New displays and removed desktops need no button anymore. A collection whose desktop is gone takes another one.
- **Reset Settings** also sets back the shortcuts, the options for links and automatic updates. It no longer turns the statistics on.
- Each collection uses the browser and the editor that you put into it, unless you choose others.
- Apps that are *Only in search* are in no other place anymore. A new place for a hidden app shows it again.
- A link belongs to the collection that you see, even if you got there without this app.
- Links that open together stay together in one browser.
- A link to an extension of your editor, for example for a sign-in, now asks instead of only failing, and opens in the editor that it was made for.
- Buttons for things that nobody can undo are red and have a place of their own. Before anything goes, the app lists what goes and what stays. The factory reset also needs a typed word.

### Fixed

- If the desktops change while you browse through collections, the switcher stays open above all windows. Before, it closed after the first step.
- The app works on older versions of Plasma 6, for example on 6.3 in Debian 13. There it used to start without ever opening the switcher.
- A removed collection takes along its own desktop and no other one. All others keep theirs.
- *Match Desktops* never removes a desktop that a collection uses on one of the displays, and only appears if there is something to do.
- If Chrome or Chromium has a window only in other collections, a link opens in one new window here, without an empty one next to it.
- A search that starts in Quick Access also finds the apps of the collection.
- If you moved the active window away with Ctrl+M, Escape stays on the desktop that you see.
- The switcher also opens the first time without a graphics card, for example in a virtual machine.
- Links no longer get lost: not while the screen is locked or the app starts, updates or ends, not if many arrive at once, and not if you do something else before the browser is ready.
- If a browser or editor fails right after its start, the link opens in the app that you used before.
- Links to files with a space in their name open in the editor.
- With several displays, a link belongs to the one with the keyboard focus, even if the window there is not in the task bar.
- The icon preview in the settings is exactly as large as the icons in the switcher.
- The settings scroll to the control that you reach with the Tab key. The arrow keys go through the list of pages, and Tab goes on to the page.
- The settings also scroll if another program sends the scrolling, for example a remote control.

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
