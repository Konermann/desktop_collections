# Desktop Collections for macOS

## Set up

You need a Mac with Apple silicon and macOS 13 or newer. The app is tested on macOS 26, so please [report](https://github.com/Konermann/desktop_collections/issues) what does not work on an older one.

The welcome window asks what the app may do. Two steps are left to you:

1. **Allow Accessibility** when macOS asks. The shortcuts and the switcher need it. A small card shows which switch to turn on.
2. **Check two options** in System Settings > Desktop & Dock > Mission Control. *Displays have separate Spaces* must be on. *Automatically rearrange Spaces based on most recent use* should be off, so that your desktops stay in order.

The app turns on the macOS shortcuts for your desktops, Control+1, Control+2 and so on, because no app can switch desktops without them. Keys that you have chosen for them stay. If the permission or a shortcut is missing later, the settings say so at the top.

Apple has not notarized the app. After a download or Homebrew, macOS therefore blocks the first start. Choose **Done** and then **Open Anyway** in System Settings > Privacy & Security.

The app belongs in Applications. If you open it right on the disk image, it offers to move there.

## Collections

A collection has one desktop on every display. With three collections and two displays:

| Collection | First display | Second display |
| --- | --- | --- |
| Work | Desktop 1 | Desktop 4 |
| Study | Desktop 2 | Desktop 5 |
| Personal | Desktop 3 | Desktop 6 |

On the first start, each of your desktops becomes a collection. When you add another collection, the app asks whether it may add a desktop for it. A removed collection then takes its desktop along, and all others keep theirs. The **Desktops** page shows all of this. Click a display there to choose another desktop on it.

The **Collections** page shows every collection as a bubble with its apps. The small switcher above follows each change.

<p align="center"><img src="../../docs/images/settings-collections.jpg" width="640" alt="The Collections page: a small switcher, and below it bubbles for Work, Study, Personal, Quick Access and Only in search. Zoom is where Work and Study overlap."></p>

| To | Do this |
| --- | --- |
| Move an app | Drag it into another bubble. |
| Use an app in several collections | Hold Command while you drag it, or drop it where bubbles overlap. |
| Add an app | Click **+** in the bubble, or drag the app there from the Finder. |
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
| Quick Access | Always at hand, in every collection. The Finder is there from the start. |
| Only in search | Show up when you type their name, or where they have a window. Notes, Calendar, Calculator and System Settings are there from the start. |
| Hidden | Never in the switcher. The button at the lower right shows this bubble. |
| Not sorted yet | Open, but in no collection. This bubble only appears while there are such apps. |

The options of an app also say how many **windows** it has. With *One in each collection*, the app opens a window if a collection has none yet. Browsers and the Finder start with this. *The same everywhere* fits apps like a music player. To see its window on every desktop, click it in the Dock with the right button and choose Options > All Desktops. The switcher recognizes such apps.

*Forget...* in the menu **⋯** of these options removes the app from all collections, the links and the statistics.

All of this also works with the keyboard. Tab goes to the bubbles, and the arrow keys go through them. Space is like a click, Return renames a collection, Delete takes an app out, and Control+Return opens the menu of a collection or an app. When you are on the name of a bubble, Option and an arrow key move it.

Command+Z takes back your last change of apps or bubbles, and Shift+Command+Z does it again.

Copies of an app, for example made with [Parall](https://parall.app), are separate apps, even if they have the same name. Rename them in their options to tell them apart.

| Shortcut | What it does |
| --- | --- |
| Control+Option+Left, Right | Go to the previous or next collection |
| Control+Option+1 to 9, 0 | Go to collection 1 to 10 |
| Control+Option+Down | Show all desktops of the current collection again, after you changed one by hand |
| Control+Option+Up | Open or close the settings |
| Option+Tab | Open the switcher |

You can change or remove all of them except the numbers on the **Shortcuts** page: click the keys and press the new ones.

The page draws your keyboard with its own letters. Point at a shortcut to see its keys, or hold some keys to see what they do. Blue keys are taken.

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

Open apps that are in no collection wait in a row of their own above the first one, **Not sorted yet**. Go up to it and click its title to sort them.

Below the name of an app is the place of its window: *Desktop 5*, or in color if it is not where it belongs.

| Color | Meaning |
| --- | --- |
| Red | The app belongs to this collection, but its window is in another one: *In Study*. In search results, the app belongs to another collection: *Switch to Study*. |
| Green | The window is here, but the app belongs to another collection: *From Personal*. |
| Blue | A Quick Access app that is running. |

The **Switcher** page changes how it looks and what it finds. Every option is a question with pictures as answers. Point at one: the picture plays, and the small switcher at the top shows the difference with your own apps.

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

Each collection uses the browser and the editor that you have put into it. You can choose others on the same page. One browser is enough for all collections, because links open in its window of this collection.

Links are checked before they are passed on, and they can never run commands. With *Check links to editors and apps*, the app also asks before a link reaches an extension of your editor, for example for a sign-in, and refuses addresses that an app has not declared. [All rules](../../shared/specs/link-routing.md)

## Activity

Shows when you used which apps: by day, by hour and by app, and from which app you went on to which. The colors are those of your collections.

<p align="center"><img src="../../docs/images/settings-activity.jpg" width="640" alt="The Activity page: columns for the last 30 days, a week with darker and lighter hours, the most used apps, and a ring of apps with lines between them."></p>

Click anything in a chart to see only what belongs to it, for example one app, one day or Tuesday mornings. Another click takes the filter away.

Only apps that you open with Desktop Collections count. It remembers the hour, the collection and the app before, for a year at most and only on this Mac, and also uses the counts to size the icons. You can turn this off or clear everything.

## Animations

What the pointer is on reacts a little, and everything in the settings starts and ends softly. If that is too fast, too slow or too much for you, choose **Diagnostics > Fine-Tune...**: sliders change how fast and how strong each kind of animation is, and you see the effect at once. If you turned on *Reduce motion* in the system settings, nearly everything rests.

## Updates

Off by default. With **General > Install updates automatically**, the app looks for a new version on GitHub once a day, checks that it was signed by the same author and installs it while you are away. **Check Now** looks once.

You can also open a newer [download](../../README.md#install) and replace the app in Applications. Your collections and settings stay.

If you installed with Homebrew, the app only tells you about new versions. Update with `brew upgrade --cask desktop-collections`.

## Files

| What | Where |
| --- | --- |
| Settings and statistics | `~/Library/Application Support/Desktop Collections/` |
| Log | `~/Library/Logs/Desktop Collections/` |

Red buttons are for things that nobody can undo, and each one first says what goes and what stays. Under General, **Reset Settings** keeps your collections and apps. **Factory Reset** deletes everything the app has stored, so you have to type a word first.

## Remove the app

1. Turn off web links and editor links on the **Links** page, so that your browser and editor are the default again.
2. Quit the app and move it to the Trash, or run `brew uninstall --cask desktop-collections`.
3. Remove its entry in System Settings > Privacy & Security > Accessibility. If you like, delete the folders above.
4. The macOS shortcuts for your desktops stay on. You can turn them off in System Settings > Keyboard > Keyboard Shortcuts > Mission Control.

## If something does not work

| Problem | Solution |
| --- | --- |
| Shortcuts do nothing | Check the Accessibility permission. If it is on, turn it off and on again. |
| Another app no longer gets Control and a number | macOS uses these keys to switch desktops. Choose others in System Settings > Keyboard > Keyboard Shortcuts > Mission Control. The app then uses those. |
| A shortcut also moves a window | Another app, for example Rectangle or Magnet, uses the same keys. Change them there or on the **Shortcuts** page. |
| Some displays do not switch | Open the settings. If a desktop still needs its macOS shortcut, you can turn it on at the top. |
| The wrong desktop appears | Press Control+Option+Down. If it stays wrong, click the display on the Desktops page and choose another desktop. |
| Two collections share a desktop | Choose *Match Desktops...* on the Desktops page. Each collection then has its own. |
| A link opens in the wrong app | The Links page says whether the app opens these links, and which browser and editor each collection has. |
| Anything else | Copy the log on the **Diagnostics** page. It can contain app and collection names, so read it before you share it. |

## Limits

- macOS does not let apps move windows to another desktop. The switcher shows where a window should be, and you move it yourself.
- Collections can use the desktops 1 to 16, because macOS has shortcuts only for these.
- The **Diagnostics** page uses undocumented parts of macOS. A macOS update can break some of its commands. Switching collections does not depend on them.
