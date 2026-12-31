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

On the first start, each of your desktops becomes a collection. Another collection takes a desktop that no other one uses. If there is none, the app asks whether it may add one. A removed collection then takes its desktop along, and all others keep theirs. The **Desktops** page shows all of this.

The **Collections** page shows every collection as a bubble with its apps. The small switcher above follows each change.

<p align="center"><img src="previews/settings-collections.png" width="560" alt="The Collections page: a small switcher, and below it bubbles for Work, Study, Personal, Quick Access and Only in search. LibreOffice Impress is where Work and Study overlap."></p>

| To | Do this |
| --- | --- |
| Move an app | Drag it into another bubble. |
| Use an app in several collections | Hold Ctrl while you drag it, or drop it where bubbles overlap. |
| Add an app | Click **+** in the bubble. |
| Take an app out | Drag it out of its bubble. |
| See the options of an app | Click it. |
| Add a collection | Click **New Collection**, or drop an app on it. |
| Rename a collection | Click its name twice. |
| Arrange the bubbles | Drag or throw them wherever you like, and the others make room. Choose *Arrange Automatically* in the menu **⋯** to start over. |
| Change the order in the switcher | Choose *Move Up* or *Move Down* in the menu **⋯** of a collection. |
| Remove a collection | Choose *Remove...* in its menu **⋯**. The app first says what goes and what stays. |

Some bubbles are not collections:

| Bubble | Its apps |
| --- | --- |
| Quick Access | Always at hand, in every collection. The file manager is there from the start. |
| Only in search | Show up when you type their name, or where they have a window. The calculator, calendar, notes and System Settings of KDE are there from the start. |
| Hidden | Never in the switcher. The button at the lower right shows this bubble. |
| Not sorted yet | Open, but in no collection. This bubble only appears while there are such apps. |

The options of an app also say how many **windows** it has. With *One in each collection*, the app opens a window if a collection has none yet. Browsers and file managers start with this. *The same everywhere* fits apps like a music player. To see its window on every desktop, click its title bar with the right button and choose Desktops > All Desktops. The switcher recognizes such windows.

*Forget...* in the menu **⋯** of these options removes the app from all collections, the links and the statistics.

All of this also works with the keyboard. Tab goes to the bubbles, and the arrow keys go through them. Space is like a click, Return renames a collection, Delete takes an app out, and the menu key or Shift+F10 opens the menu of a collection or an app. When you are on the name of a bubble, Alt and an arrow key move it.

Ctrl+Z takes back your last change of apps or bubbles, and Ctrl+Shift+Z does it again.

| Shortcut | What it does |
| --- | --- |
| Meta+Tab | Open the switcher |
| Meta+Ctrl+F5, F6 | Go to the previous or next collection |
| Meta+Ctrl+1 to 9, 0 | Go to collection 1 to 10 |
| Meta+Ctrl+Home | Show all desktops of the current collection again, after you changed one by hand |
| Meta+Ctrl+Up | Open or close the settings |

You can change or remove each of them on the **Shortcuts** page: click the keys and press the new ones. If KDE reacts to a key before the page can record it, choose **Type Instead** and write it, for example `Meta+Tab`.

The page draws your keyboard with its own letters. Point at a shortcut to see its keys, or hold some keys to see what they do. Blue keys are taken. If the drawn keyboard has another shape than yours, choose the model of your keyboard in System Settings > Keyboard.

### Separate desktops for each display

KDE can also switch the desktops of each display on their own: System Settings > Window Management > Virtual Desktops > *Switch desktops independently for each screen*. A collection then has one desktop on every display. Click a display on the Desktops page to choose it. With three collections and two displays:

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

Open apps that are in no collection wait in a row of their own above the first one, **Not sorted yet**. Go up to it and click its title to sort them.

Below the name of an app is the place of its window: *Desktop 5*, or in color if it is not where it belongs.

| Color | Meaning |
| --- | --- |
| Red | The app belongs to this collection, but its window is in another one: *In Study*. In search results, the app belongs to another collection: *Switch to Study*. |
| Green | The window is here, but the app belongs to another collection: *From Personal*. |
| Blue | A Quick Access app that is running. |

| Search in every collection | Light or dark, like KDE |
| --- | --- |
| <img src="previews/overlay-search.png" width="400" alt="Typing fi finds Firefox and LibreOffice Impress here, and LibreOffice Writer in Study."> | <img src="previews/overlay-light.png" width="400" alt="The same switcher in light colors."> |

The **Switcher** page changes how it looks and what it finds. Every option is a question with pictures as answers. Point at one: the picture plays, and the small switcher at the top shows the difference with your own apps.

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

Each collection uses the browser and the editor that you have put into it. You can choose others on the same page. One browser is enough for all collections, because links open in its window of this collection.

Links are checked before they are passed on, and they can never run commands. With *Check links to editors and apps*, the app also asks before a link reaches an extension of your editor, for example for a sign-in, and refuses addresses that an app has not declared. [All rules](../../shared/specs/link-routing.md)

## Activity

Shows when you used which apps: by day, by hour and by app, and from which app you went on to which. The colors are those of your collections.

<p align="center"><img src="previews/settings-activity.png" width="560" alt="The Activity page: columns for the last 30 days, a week with darker and lighter hours, the most used apps, and a ring of apps with lines between them."></p>

Click anything in a chart to see only what belongs to it, for example one app, one day or Tuesday mornings. Another click takes the filter away.

Only apps that you open with Desktop Collections count. It remembers the hour, the collection and the app before, for a year at most and only on this computer, and also uses the counts to size the icons. You can turn this off or clear everything.

## Animations

What the pointer is on reacts a little, and everything in the settings starts and ends softly. If that is too fast, too slow or too much for you, choose **Diagnostics > Fine-Tune...**: sliders change how fast and how strong each kind of animation is, and you see the effect at once. If you turned off animations in KDE, nearly everything rests.

## Updates

Off by default. With **General > Install updates automatically**, the app looks for a new version on GitHub once a day and installs it. **Check Now** looks once. The same works in a terminal:

```sh
~/.local/bin/desktop-collections-setup update
```

Or open a newer [download](../../README.md#install) like the first one. Your collections and settings stay.

An automatic download has to match the checksum that was published with it and has to start on your computer. Otherwise the version you have stays. The checksum finds damaged files. It cannot help if somebody takes over the project on GitHub.

## Files

Everything belongs to your user and works without root.

| What | Where |
| --- | --- |
| Settings | `~/.config/desktop-collections/` |
| Activity and the apps that opened links before | `~/.local/state/desktop-collections/` |
| Program | `~/.local/bin/desktop-collections` and `desktop-collections-setup` |

There is also an entry in the application menu with its icon and, if you turn them on, entries for the start at login, links and updates. If you have set `XDG_CONFIG_HOME`, `XDG_STATE_HOME` or `XDG_DATA_HOME`, the app uses these folders.

Red buttons are for things that nobody can undo, and each one first says what goes and what stays. Under General, **Reset Settings** keeps your collections and apps. **Factory Reset** deletes everything the app has stored, so you have to type a word first.

## Remove the app

```sh
~/.local/bin/desktop-collections-setup uninstall
```

This removes all of the files above except settings and activity. KDE has its keys back, and your browser and editor open links again. If you do not need the settings and the activity anymore, delete these two folders.

## If something does not work

| Problem | Solution |
| --- | --- |
| Shortcuts do nothing | Check on the Shortcuts page that they are on and that no key is marked in red. |
| The wrong desktop appears | Press Meta+Ctrl+Home. If it stays wrong, click the display on the Desktops page and choose another desktop. |
| Two collections share a desktop | Choose *Match Desktops...* on the Desktops page. Each collection then has its own. |
| A link opens in the wrong app | The Links page says whether the app opens these links, and which browser and editor each collection has. |
| A window does not belong to its app | Click the app on the Collections page, choose *More Options* in its menu **⋯** and set *Identifier of its windows*. |
| An update did not arrive | `journalctl --user -u desktop-collections-update` says why. |
| Anything else | `journalctl --user -t desktop-collections` shows the messages of the app. The **Diagnostics** page shows what it knows about displays, desktops and windows. That includes window titles, so read it before you share it. |

## Limits

- Only KDE Plasma on Wayland has the interfaces that the app needs. It does not run on GNOME or on X11.
- The app creates at most 20 virtual desktops.
- If KWin crashes, the app ends as well. Start it again from the application menu.
