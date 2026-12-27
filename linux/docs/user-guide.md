# Desktop Collections for Linux

<p align="center"><img src="previews/overlay-collection.png" width="760" alt="The switcher over a desktop with a browser: Work in the middle, Quick Access and Personal above it, Study below."></p>

## Set up

You need KDE Plasma 6 on Wayland. The app is tested on Plasma 6.8 and on 6.3, the version of Debian 13. Before Plasma 6.7, KDE itself cannot show a separate desktop on each display, so all displays switch together.

Releases are made for x86-64 processors. On others, [build the app yourself](architecture.md#build-and-test).

After the [installation](../../README.md#install), a welcome window asks what the app may do. Nothing changes before you choose **Continue**. You can change everything later in the settings.

The shortcuts take over Meta+Tab and Meta+Ctrl+Up, which KDE uses itself. Alt+Tab stays as it is. If you turn the shortcuts off or remove the app, KDE has its keys back.

If a key belongs to something else, the **Shortcuts** page says so in red. **Reassign** next to it gives the key to Desktop Collections.

<p align="center"><img src="previews/settings-shortcuts.png" width="560" alt="The Shortcuts page with the keys of each action. One key is used by KWin, with the button Reassign next to it."></p>

The app stays in the background when you close the settings and has an icon in the system tray.

## Collections

A collection is a named virtual desktop with its apps. Switching to it changes all displays together.

On the first start, each of your desktops becomes a collection. Another collection takes a desktop that no other one uses. If there is none, the app asks whether it may add one. A removed collection then takes its desktop along, and all others keep theirs. You can change this under General.

The **Collections** page shows a card for each collection. Click it to see its desktops, its apps, and the browser and editor for its links. **+** adds a collection, and the menu **⋯** of a card renames, moves or removes it.

<p align="center"><img src="previews/settings-collections.png" width="560" alt="The Collections page with Work, Study and Personal. Below them the two displays and the apps of Work, with the options of Firefox."></p>

**Add** puts apps into the collection. Click an app to decide where it appears:

- **A collection:** the app is shown there. Apps without a collection appear in the first one while they run.
- **Quick Access:** the app is always at hand, in every collection.
- **Only in search:** the app shows up when you type its name, or where it has a window.

**Own window in each collection** is on for browsers and file managers: if a collection has no window of the app yet, the app opens one. Turn it on for any other app that you use in several collections.

Windows that KDE shows on all desktops are at home in every collection. The switcher recognizes them.

*Hide from Switcher* in the menu **⋯** of the app removes it from the switcher. The **Switcher** page lists the hidden apps. *Forget...* removes the app from all collections, the links and the statistics.

| Shortcut | What it does |
| --- | --- |
| Meta+Tab | Open the switcher |
| Meta+Ctrl+F5, F6 | Go to the previous or next collection |
| Meta+Ctrl+1 to 9, 0 | Go to collection 1 to 10 |
| Meta+Ctrl+Home | Show all desktops of the current collection again, after you changed one by hand |
| Meta+Ctrl+Up | Open or close the settings |

You can change or remove each of them on the **Shortcuts** page: click the keys and press the new ones. If KDE reacts to a key before the page can record it, choose **Type Instead** and write it, for example `Meta+Tab`.

### Separate desktops for each display

KDE can also switch the desktops of each display on their own: System Settings > Window Management > Virtual Desktops > *Switch desktops independently for each screen*. A collection then has one desktop on every display. Click a display on the Collections page to choose it. With three collections and two displays:

| Collection | First display | Second display |
| --- | --- | --- |
| Work | Desktop 1 | Desktop 4 |
| Study | Desktop 2 | Desktop 5 |
| Personal | Desktop 3 | Desktop 6 |

## Switcher

| Key | What it does |
| --- | --- |
| Tab, Left, Right, mouse wheel | Select an app |
| 1 to 9, 0 | Select app 1 to 10 |
| Up, Down | Look into another collection |
| Alt | Go to Quick Access. Ctrl goes back. |
| Alt+number | Select an app in Quick Access |
| Letters | Search |
| Return, click | Open the selected app |
| Ctrl+M | Move the selected window to the desktop where it belongs |
| Ctrl+P | Show the selected window on all desktops |
| Escape, click outside | Close the switcher |

The second line of a tile shows display and desktop: *M2 D5* is desktop 5 on the second display.

| Color | Meaning |
| --- | --- |
| Red | The app belongs to this collection, but its window is in another one: *In Study*. In search results, the app belongs to another collection: *Switch to Study*. |
| Green | The window is here, but the app belongs to another collection: *From Personal*. |
| Blue | A Quick Access app that is running. |

| Search in every collection | Light or dark, like KDE |
| --- | --- |
| <img src="previews/overlay-search.png" width="400" alt="Typing fi finds Firefox here and LibreOffice in Study."> | <img src="previews/overlay-light.png" width="400" alt="The same switcher in light colors."> |

The **Switcher** page changes how it looks and what it finds. The small switcher at the top has your own apps and shows what an option does when the pointer is on it.

<p align="center"><img src="previews/settings-switcher.png" width="560" alt="The Switcher page. A small switcher with the apps of Work at the top, below it three ways to show Quick Access."></p>

## Links

The **Links** page has three independent parts:

- **Web links** and web pages on your computer open in the browser of the collection that you see. Desktop Collections becomes the default browser for this and hands everything on. If you turn it off, your previous browser is the default again.
- **Editor links** (`vscode://`, `vscodium://` and `cursor://`) open in Visual Studio Code, VSCodium or Cursor, depending on the collection.
- **Links to apps** let scripts and notes open an app. Only apps on your list are allowed. Copy the link there:

  ```text
  desktop-collections://open/<app>
  desktop-collections://open/<app>?collection=<collection>
  desktop-collections://open/<app>?url=<encoded address>
  ```

You choose the browser and the editor of each collection on the Collections page. One browser is enough for all of them, because links open in its window of this collection.

Links are checked before they are passed on, and they can never run commands. With *Check links to editors and apps*, the app also asks before a link reaches an extension of your editor, for example for a sign-in, and refuses addresses that an app has not declared. [All rules](../../shared/specs/link-routing.md)

## Activity

Counts how often Desktop Collections opened each app, and uses the counts to size the icons. You can turn it off or clear everything.

## Updates

Off by default. With **General > Install updates automatically**, the app looks for a new version on GitHub once a day and installs it. **Check Now** looks once. The same works in a terminal:

```sh
~/.local/bin/desktop-collections-setup update
```

A download has to match the checksum that was published with it and has to start on your computer. Otherwise the version you have stays. The checksum finds damaged files. It cannot help if somebody takes over the project on GitHub.

## Files

Everything belongs to your user and works without root.

| What | Where |
| --- | --- |
| Settings | `~/.config/desktop-collections/` |
| Activity and the apps that opened links before | `~/.local/state/desktop-collections/` |
| Program | `~/.local/bin/desktop-collections` and `desktop-collections-setup` |

There is also an entry in the application menu with its icon and, if you turn them on, entries for the start at login, links and updates. If you have set `XDG_CONFIG_HOME`, `XDG_STATE_HOME` or `XDG_DATA_HOME`, the app uses these folders.

Under General, **Reset Settings** keeps your collections and apps. **Factory Reset** deletes everything the app has stored.

## Remove the app

```sh
~/.local/bin/desktop-collections-setup uninstall
```

This removes all of the files above except settings and activity. KDE has its keys back, and your browser and editor open links again. If you do not need the settings and the activity anymore, delete these two folders.

## If something does not work

| Problem | Solution |
| --- | --- |
| Shortcuts do nothing | Check on the Shortcuts page that they are on and that no key is marked in red. |
| The wrong desktop appears | Press Meta+Ctrl+Home. If it stays wrong, click the display on the Collections page and choose another desktop. |
| Two collections share a desktop | Choose *Match Desktops to Collections* in the menu **⋯** next to *Desktops* on the Collections page. Each collection then has its own. |
| A display was added or removed | Choose *Refresh Displays* in the same menu. |
| A link opens in the wrong app | The Links page says whether the app opens these links. The Collections page has the browser and the editor of each collection. |
| A window does not belong to its app | Click the app on the Collections page, choose *More Options* in its menu **⋯** and set *Identifier of its windows*. |
| An update did not arrive | `journalctl --user -u desktop-collections-update` says why. |
| Anything else | `journalctl --user -t desktop-collections` shows the messages of the app. The **Diagnostics** page shows what it knows about displays, desktops and windows. That includes window titles, so read it before you share it. |

## Limits

- Only KDE Plasma on Wayland has the interfaces that the app needs. It does not run on GNOME or on X11.
- The app creates at most 20 virtual desktops.
- If KWin crashes, the app ends as well. Start it again from the application menu.
