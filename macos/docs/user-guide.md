# Desktop Collections for macOS

## Set up

You need a Mac with Apple silicon and macOS 13 or newer. The welcome window helps with these steps:

1. **Let macOS switch to your desktops.** In System Settings > Keyboard > Keyboard Shortcuts > Mission Control, turn on every *Switch to Desktop* entry. Use Control+1 to Control+0 for desktops 1 to 10 and Control+Option+1 to Control+Option+0 for desktops 11 to 20. An entry appears once its desktop exists.
2. **Check two options** in System Settings > Desktop & Dock > Mission Control. *Displays have separate Spaces* must be on. *Automatically rearrange Spaces based on most recent use* should be off, so that desktops keep their numbers.
3. **Allow Accessibility** when macOS asks. Shortcuts and the switcher need it.

If macOS refuses to open the app because it cannot check it, choose System Settings > Privacy & Security > Open Anyway. This can happen if you downloaded the ZIP file yourself or used Homebrew.

## Collections

A collection has one desktop on every display. With three collections and two displays:

| Collection | First display | Second display |
| --- | --- | --- |
| Work | Desktop 1 | Desktop 4 |
| Study | Desktop 2 | Desktop 5 |
| Personal | Desktop 3 | Desktop 6 |

The app adds and removes desktops in Mission Control so that each collection has its own. You can turn this off under General.

The **Collections** page shows a card for each collection. Click it to see its desktops, its apps, and the browser and editor for its links. **+** adds a collection, and the menu **⋯** of a card renames, moves or removes it. Click a display to choose another desktop on it.

<p align="center"><img src="../../docs/images/settings-collections.jpg" width="640" alt="The Collections page with Work, Study and Personal. Below them the two displays and the apps of Work, with the options of VS Code."></p>

**Add** puts apps into the collection. Click an app to decide where it appears:

- **A collection:** the app is shown there. Apps without a collection appear in the first one while they run.
- **Quick Access:** the app is always at hand, in every collection.
- **Only in search:** the app shows up when you type its name, or where it has a window.

Two options are about its windows:

- **Own window in each collection:** for a browser or the Finder. If a collection has no window yet, the app opens one.
- **On all desktops:** its windows never count as misplaced.

*Hide from Switcher* in the menu **⋯** of the app removes it from the switcher. The **Switcher** page lists the hidden apps.

Copies of an app, for example made with [Parall](https://parall.app), are separate apps, even if they have the same name. Rename them here to tell them apart.

| Shortcut | What it does |
| --- | --- |
| Control+Option+Left, Right | Go to the previous or next collection |
| Control+Option+1 to 9, 0 | Go to collection 1 to 10 |
| Control+Option+Down | Show all desktops of the current collection again, after you changed one by hand |
| Control+Option+Up | Open or close the settings |
| Option+Tab | Open the switcher |

You can change or remove all of them except the numbers on the **Shortcuts** page: click the keys and press the new ones.

## Switcher

| Key | What it does |
| --- | --- |
| Tab, Left, Right, mouse wheel | Select an app |
| 1 to 9, 0 | Select app 1 to 10 |
| Up, Down | Look into another collection |
| Command | Go to Quick Access. Option goes back. |
| Command+number | Select an app in Quick Access |
| Letters | Search |
| Return, click | Open the selected app |
| Escape, click outside | Close the switcher |

The second line of a tile shows display and desktop: *M2 D5* is desktop 5 on the second display.

| Color | Meaning |
| --- | --- |
| Red | The app belongs to this collection, but its window is on another desktop. The arrow shows where the window should be. In search results: the app is in another collection. |
| Green | The window is here, but the app belongs to another collection. |
| Blue | A Quick Access app that is running. |

The **Switcher** page changes how it looks and what it finds. The small switcher at the top has your own apps and shows what an option does when the pointer is on it.

<p align="center"><img src="../../docs/images/settings-switcher.jpg" width="640" alt="The Switcher page. A small switcher with the apps of Work at the top, below it three ways to show Quick Access."></p>

## Links

The **Links** page has three independent parts:

- **Web links** and web pages on your Mac open in the browser of the collection that you see. Desktop Collections becomes the default browser for this and hands everything on. If you turn it off, your previous browser is the default again.
- **Editor links** (`vscode://`, `vscodium://` and `cursor://`) open in Visual Studio Code, VSCodium or Cursor, depending on the collection.
- **Links to apps** let scripts and notes open an app. Only apps on your list are allowed. Copy the link there:

  ```text
  desktop-collections://open/<app>
  desktop-collections://open/<app>?collection=<collection>
  desktop-collections://open/<app>?url=<encoded address>
  ```

You choose the browser and the editor of each collection on the Collections page. One browser is enough for all of them: turn on **Own window in each collection**, and links open in the window of this collection.

Links are checked before they are passed on, and they can never run commands. With *Check links to editors and apps*, the app also asks before a link reaches an extension of your editor, for example for a sign-in, and refuses addresses that an app has not declared. [All rules](../../shared/specs/link-routing.md)

## Activity

Counts how often Desktop Collections opened each app, and uses the counts to size the icons. You can turn it off, remove single apps or clear everything.

## Updates

Off by default. With **General > Install updates automatically**, the app looks for a new version on GitHub once a day, checks that it was signed by the same author and installs it while you are away. **Check Now** looks once.

If you installed with Homebrew, the app only tells you about new versions. Update with `brew upgrade --cask desktop-collections`.

## Files

| What | Where |
| --- | --- |
| Settings and statistics | `~/Library/Application Support/Desktop Collections/` |
| Log | `~/Library/Logs/Desktop Collections/` |

Under General, **Reset Settings** keeps your collections and apps. **Factory Reset** deletes everything the app has stored.

## Remove the app

1. Turn off web links and editor links on the **Links** page, so that your browser and editor are the default again.
2. Quit the app and move it to the Trash, or run `brew uninstall --cask desktop-collections`.
3. Remove its entry in System Settings > Privacy & Security > Accessibility. If you like, delete the folders above.

## If something does not work

| Problem | Solution |
| --- | --- |
| Shortcuts do nothing | Check the Accessibility permission. If it is on, turn it off and on again. |
| Some displays do not switch | Check the *Switch to Desktop* shortcuts from the setup. Every desktop needs one. |
| The wrong desktop appears | Press Control+Option+Down. If it stays wrong, choose *Match Desktops to Collections* in the menu **⋯** next to *Desktops* on the Collections page. |
| A display was added or removed | Choose *Refresh Displays* in the same menu. |
| A link opens in the wrong app | The Links page says whether the app opens these links. The Collections page has the browser and the editor of each collection. |
| Anything else | Copy the log on the **Diagnostics** page. It can contain app and collection names, so read it before you share it. |

## Limits

- macOS does not let apps move windows to another desktop. The switcher shows where a window should be, and you move it yourself.
- Collections can use the desktops 1 to 20, because macOS has shortcuts only for these.
- The **Diagnostics** page uses undocumented parts of macOS. A macOS update can break some of its commands. Switching collections does not depend on them.
