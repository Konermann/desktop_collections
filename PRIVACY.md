# Privacy

Desktop Collections has no account, no analytics, no ads and no server of its own. What it stores stays on your computer, in files that only you can read.

## What it stores

| | Contents |
| --- | --- |
| Settings | Your collections, shortcuts, assigned apps and link rules |
| Activity | How often Desktop Collections opened an app, and a daily total for the last 30 days. For a year also the hour, the collection and the app before. Apps are stored as fingerprints. On macOS, the file with the counts also contains their names and the day of the last use. |
| Log (macOS) | App and collection names, desktops, file paths of apps and error messages. Never links or window titles. |

| | macOS | Linux |
| --- | --- | --- |
| Settings | `~/Library/Application Support/Desktop Collections/` | `~/.config/desktop-collections/` |
| Activity | in the same folder | `~/.local/state/desktop-collections/` |
| Log | `~/Library/Logs/Desktop Collections/` | messages in the system journal |

You can turn off activity or clear it on the Activity page. *Forget...* in the menu **⋯** of an app deletes only this app from it.

## What it reads while it runs

To show and switch apps, it reads your displays, desktops, running apps, windows and window titles. If one app runs several times, for example as copies made with Parall, the macOS app also looks at the arguments of these processes and keeps only which copy it is. None of this is stored or sent.

## When it goes online

Only to look for updates, and only if you turn on automatic updates or start a check yourself. It then asks GitHub for the list of versions and downloads a new one. GitHub sees your IP address, as with every visit, but nothing about you or your apps.

Links that you open go to your browser or app, which follow their own privacy rules.

## What it asks for on macOS

| Permission | Why |
| --- | --- |
| Accessibility | Notice the shortcuts, bring windows to the front, and add or remove desktops in Mission Control if you agree. Key presses are neither stored nor sent. |
| Automation | Only a fallback: hand a link to the right one of two open copies of an app, should macOS ever stop allowing this by itself. |
| Login item | Start when you log in, if you want that |
| Default app for web links, web pages, and links to VS Code, VSCodium and Cursor | Open links in the app of the collection. The welcome window asks you, and turning this off gives them back to the previous app. |

## Delete everything

- **macOS:** General > Factory Reset. If you remove the app, also delete its entries under System Settings > Privacy & Security.
- **Linux:** run `~/.local/bin/desktop-collections-setup uninstall`, then delete the two folders above.
