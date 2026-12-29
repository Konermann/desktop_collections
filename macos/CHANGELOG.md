# Changelog of the macOS app

What changed for users, newest first. Versions follow [Semantic Versioning](https://semver.org/) and are tagged `macos-vX.Y.Z`. The Linux app has [its own versions](../linux/CHANGELOG.md).

## [Unreleased]

### Added

- One click turns on the macOS shortcuts that switch desktops, and new desktops get theirs by themselves. If something is still missing, the settings say so at the top. For the Accessibility permission, a small card shows which switch to turn on in the system settings.
- The *Shortcuts* page draws your keyboard with its own letters. Point at a shortcut to see its keys, or hold some keys to see what they do.
- The *Activity* page shows when you used which apps, by day, hour and app, and from which app you went on to which. Click anything in a chart to filter all others. For this, the app remembers the hour, the collection and the app before, for a year at most and only on this Mac. What it counted before stays.
- *Diagnostics* has sliders for how fast and how strong each kind of animation in the settings is.
- Browsers and the Finder have a window of their own in each collection. You can turn it off for each app.
- Web pages on your Mac (`.html`) open in the browser of the collection, not only links to websites.
- Links to VSCodium and Cursor (`vscodium://`, `cursor://`) open in the editor of the collection, as links to VS Code already do.

### Changed

- The *Collections* page shows collections as bubbles with their apps. Drag an app into another bubble to move it, or hold Command to keep it in both. Bubbles overlap where they share apps, and stay connected if you pull them apart. Quick Access, *Only in search* and hidden apps are bubbles too, and the small switcher above follows every change.
- Arrange the bubbles as you like: drag them, throw them, push others aside, or move them with Option and the arrow keys. They stay where you leave them, and Command-Z takes it back. The order in the switcher only changes with *Move Up* and *Move Down* in the menu of a collection.
- Open apps that are in no collection no longer land in the first one. They wait in a row of their own above it, *Not sorted yet*. Go up to it and click its title to sort them.
- The *Switcher* page asks one question for each option, with moving pictures as answers. The small switcher at the top shows the difference with your own apps, and its text stays large enough to read.
- A page of its own for desktops, and the browser and the editor of each collection are on the *Links* page.
- The settings react to the pointer: the highlight slides from row to row, and what you can click leans toward it a little. Every movement starts and ends softly. While a page scrolls, or if your system asks for less motion, all of this rests.
- The switcher uses words instead of codes like *M1 D2*: a window is on *Desktop 2*, *In Study* or *From Personal*, and the title of a collection says *Desktops 1 and 4*. Its number is a gray badge before the name.
- The smaller rows of the switcher only show icons and names. The names are larger, and the whole switcher is a little lower.
- The switcher knows which apps are on all desktops. You no longer have to set this.
- The app asks before it adds or removes a desktop for the first time. On the first start, each desktop becomes a collection, and no desktop is added.
- The welcome window offers links to websites as well as links to your editor. Both are on unless you change it.
- If you start for the first time, the Finder is in Quick Access. Notes, Calendar, Calculator and System Settings are only in search.
- *Refresh Displays* and *Reset Desktop Numbers* are gone, because the app follows displays and desktops by itself. *Match Desktops* only appears if there is something to do.
- The switcher appears almost at once, and so does the next collection, because both are drawn before you press a key. All other keys are at least twice as fast.
- The app does much less in the background and needs much less memory there. Some seconds after the switcher or the settings have closed, what they needed is free again.
- The pages of the settings open faster, above all *Links*.
- Each collection uses the browser and the editor that you put into it, unless you choose others.
- Apps that are *Only in search* are in no other place anymore. A new place for a hidden app shows it again.
- A link belongs to the collection that you see, even if you got there with a swipe or in Mission Control.
- Links that open together stay together in one browser.
- Links and *reopen* no longer need the permission to control other apps, not even if two copies of an app are open.
- A link to an extension of your editor, for example for a sign-in, now asks instead of doing nothing, and opens in the editor that it was made for.
- Buttons for things that nobody can undo are red and have a place of their own. Before anything goes, the app lists what goes and what stays. The factory reset also needs a typed word.

### Fixed

- If the desktops change while you browse through collections, the switcher stays open above all windows. Before, it closed after the first step.
- If you open the switcher from a password field, it gets what you type. Before, macOS kept the keys in the field.
- A click on *Quick Access* in the switcher keeps the collection that you came from below it, as the Command key does.
- The app offers the 16 desktops that macOS has shortcuts for. Before, it also offered four that it could never reach.
- Apps that live in the menu bar, for example Bitwarden, show their window when you choose them. Before, each try started one more hidden copy.
- A removed collection takes along its own desktop and no other one. All others keep theirs, also if you add, remove or move desktops in Mission Control.
- Links and starts reach your Chrome, even if a web app or a tool keeps a second one running without a window. If two are open, links go to the one with your usual data.
- A link right after the start of a browser opens at once. Before, it could take 8 seconds.
- New windows of Safari open if you use several profiles.
- Links no longer get lost: a message says why one did not open, and lets you copy it. A link that hangs does not hold up the next one, and several messages appear one after the other.
- A link opens in the window of its collection, even if you see another collection by then or on a second display.
- Links reach the right copy of an app that you installed twice or copied with Parall, also if this copy has to start first.
- An automatic update waits until all links are open.
- Web links open while the welcome window is still open.
- The icon preview in the settings is exactly as large as the icons in the switcher.
- Both ends of the sliders for icon sizes work with the keyboard and with VoiceOver. Tab goes from one to the other.
- Safari and other apps that macOS keeps in another folder count as one app, also in the list of browsers.
- Copies of an app with the same name can be told apart in the lists of browsers and editors.
- The app always starts again after the one-line installer has updated it. In rare cases, it stayed closed.

## [0.2.0] - 2026-12-23

### Added

- Install with one line in the Terminal or with Homebrew. The app now belongs in the Applications folder.
- Automatic updates. They are off until you turn them on.
- Letters also search while Option is still held after Option+Tab.
- **Factory Reset** also deletes the log and shows the welcome window again.

### Changed

- The switcher opens and changes collections almost twice as fast.
- Titles are centered, and each tile names its desktop in a short form. Connection lines run behind the icons, and names stay readable over bright windows.
- An app found in another collection shows where it is, for example "Switch to Study", instead of looking misplaced.
- Activity counts only apps that you opened with Desktop Collections, by days of your time zone.
- There is a single log file, in `~/Library/Logs/Desktop Collections`. It contains no links or window titles.
- **Reset Settings** keeps your choice for VS Code links.
- Settings have titled groups, and the welcome window is clearer.

### Fixed

- Collection shortcuts work right after you allow Accessibility, without a restart of the app.
- If one display belongs to a desktop above 20, for which macOS has no shortcut, the other displays still switch, and the app names the desktop that did not.
- Fullscreen windows stay in their collection, and the switcher goes straight to them.
- Changing one setting no longer overwrites other settings with old values.
- Web links that contain a user name or encoded line breaks open. A slow browser gets a link only once, and a failed desktop switch no longer loses it.
- Shortcuts keep working if you leave the settings while recording one.
- Mission Control closes again if adding or removing a desktop fails.
- The app saves everything when it is stopped and stays in the background when it restarts.
- Safari and other apps behind a link in the file system no longer look like an alias.

### Security

- Links that read files or run scripts (`file`, `javascript`, `data`, `blob`) are always refused. The check for editor links covers all editors based on VS Code.
- Damaged settings are never overwritten without a copy.

## [0.1.0] - 2026-12-13

The first version.

- Collections: named groups of desktops across all displays, with shortcuts to switch between them.
- A switcher for the apps of the current collection and its neighbors, with search, Quick Access, Search Only and hidden apps, and colors for windows that are in the wrong place.
- A separate window for each collection, and separate handling of app copies made with Parall.
- Links open in the browser or editor of the current collection.
- Activity counts that stay on the Mac and can size the icons.
