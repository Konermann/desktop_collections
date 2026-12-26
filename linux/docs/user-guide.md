# Desktop Collections for Linux

<p align="center"><img src="previews/overlay-collection.png" width="760" alt="The switcher over a desktop with a browser: Work in the middle, Quick Access and Personal above it, Study below."></p>

## Set up

You need KDE Plasma 6 on Wayland. The app is tested on Plasma 6.8 and on 6.3, the version of Debian 13. Before Plasma 6.7, KDE itself cannot show a separate desktop on each display, so all displays switch together.

Releases are made for x86-64 processors. On others, [build the app yourself](architecture.md#build-and-test).

After the [installation](../../README.md#install) the settings open, and every virtual desktop you have is a collection already. Two steps are left:

1. **Turn on the shortcuts.** On the **Shortcuts** page, choose *Enable Desktop Collections Shortcuts*.
2. **Take over keys that KDE uses.** Plasma often has its own action for Meta+Tab and Meta+Ctrl+Up. The page then names this action in red, and **Reassign** next to it gives the key to Desktop Collections.

If you want the app to be there after every login, turn on **General > Start Desktop Collections at Login**. It stays in the background when you close the settings and has an icon in the system tray.

## Collections

A collection is a named virtual desktop with its apps. Switching to it changes all displays together. On the **Collections** page you add, rename and reorder collections. The app adds and removes virtual desktops so that each collection has its own. You can turn this off under General.

<p align="center"><img src="previews/settings-collections.png" width="560" alt="The Collections page with Work, Study and Personal, and the desktop of Work on two displays."></p>

KDE can also switch the desktops of each display on their own: System Settings > Window Management > Virtual Desktops > *Switch desktops independently for each screen*. A collection then has one desktop on every display, and you choose them on the same page. With three collections and two displays:

| Collection | First display | Second display |
| --- | --- | --- |
| Work | Desktop 1 | Desktop 4 |
| Study | Desktop 2 | Desktop 5 |
| Personal | Desktop 3 | Desktop 6 |

| Shortcut | What it does |
| --- | --- |
| Meta+Tab | Open the switcher |
| Meta+Ctrl+F5, F6 | Go to the previous or next collection |
| Meta+Ctrl+1 to 9, 0 | Go to collection 1 to 10 |
| Meta+Ctrl+Home | Show all desktops of the current collection again, after you changed one by hand |
| Meta+Ctrl+Up | Open or close the settings |

You can change or turn off each of them on the **Shortcuts** page. If KDE reacts to a key before the page can record it, choose **Type…** and write it, for example `Meta+Tab`.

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
| Red | The app belongs to this collection, but its window is on another desktop. The arrow shows where the window should be. In search results: the app is in another collection. |
| Green | The window is here, but the app belongs to another collection. |
| Blue | A Quick Access app that is running. |

| Search in every collection | Light or dark, like KDE |
| --- | --- |
| <img src="previews/overlay-search.png" width="400" alt="Typing fi finds Firefox here and LibreOffice in Study."> | <img src="previews/overlay-light.png" width="400" alt="The same switcher in light colors."> |

On the **App Switcher** page you decide where each app appears. Click the apps, choose one or more places and press **Add Highlighted**. A double click on an app shows all its options.

- **A collection:** the app is shown there. New apps start in the first collection.
- **Quick Access:** the app is always shown at the top.
- **Search Only:** the app appears only when you search for it.
- **Window per Collection:** a browser or the file manager gets a separate window in each collection. If one is missing, the app opens it.
- **All Desktops:** windows of the app never count as misplaced.
- **Hide from Switcher:** the app is never shown.

<p align="center"><img src="previews/settings-apps.png" width="560" alt="The App Switcher page with the running apps and the apps of each collection."></p>

## Links

The **Link Routing** page has three independent parts:

- **Web links** and web pages on your computer open in the browser of the collection you see. Desktop Collections becomes the default browser for this and hands everything on. If you turn it off, your previous browser is the default again.
- **Editor links** (`vscode://`, `vscodium://` and `cursor://`) open in Visual Studio Code, VSCodium or Cursor, depending on the collection.
- **Application links** let scripts and notes open an app. Only apps on your list are allowed. Copy the link there:

  ```text
  desktop-collections://open/<app>
  desktop-collections://open/<app>?collection=<collection>
  desktop-collections://open/<app>?url=<encoded address>
  ```

One browser is enough for all collections: set it to **Window per Collection** (see above), and links open in the window of this collection.

Links are checked before they are passed on, and they can never run commands. With *Validate Editor and Application Link Payloads*, the app also asks before a link reaches an extension of your editor, for example for a sign-in, and refuses addresses that an app has not declared. [All rules](../../shared/specs/link-routing.md)

## Activity

Counts how often Desktop Collections opened each app, and uses the counts to size the icons. You can turn it off, remove single apps or clear everything.

## Updates

<p align="center"><img src="previews/settings-general.png" width="560" alt="The General page with start at login, appearance, desktops and options for the switcher."></p>

Off by default. With **General > Automatic Updates**, the app looks for a new version on GitHub once a day and installs it. **Check Now** looks once. The same works in a terminal:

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

**Reset Switcher Settings** under General keeps your collections and apps.

## Remove the app

```sh
~/.local/bin/desktop-collections-setup uninstall
```

This removes all of the files above except settings and activity, and your browser and editor open links again. Two things are left for you:

- Delete the two folders with settings and activity if you do not need them anymore.
- Give keys that you took over with *Reassign* back to KDE in System Settings > Keyboard > Shortcuts.

## If something does not work

| Problem | Solution |
| --- | --- |
| Shortcuts do nothing | Check on the Shortcuts page that they are on and that no key is marked in red. |
| The wrong desktop appears | Press Meta+Ctrl+Home. If it stays wrong, choose *Match virtual desktops to collections* (⊞) on the Collections page. |
| A display was added or removed | Choose *Refresh displays* (↻) on the Collections page. |
| A link opens in the wrong app | Look at the Link Routing page. It says whether routing is active, and you choose the app for each collection there. |
| A window does not belong to its app | On the App Switcher page, double-click the app and set *Window identity match*. |
| An update did not arrive | `journalctl --user -u desktop-collections-update` says why. |
| Anything else | `journalctl --user -t desktop-collections` shows the messages of the app. **Space Diagnostics** shows what it knows about displays, desktops and windows. That includes window titles, so read it before you share it. |

## Limits

- Only KDE Plasma on Wayland has the interfaces that the app needs. It does not run on GNOME or on X11.
- The app creates at most 20 virtual desktops.
- If KWin crashes, the app ends as well. Start it again from the application menu.
