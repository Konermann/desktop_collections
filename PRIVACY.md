# Privacy

Desktop Collections has no account, no analytics, no ads and no server of its own. What it stores stays on your computer, in files that only you can read.

## What it stores

| | Contents |
| --- | --- |
| Settings | Your collections, shortcuts, assigned apps and link rules |
| Activity | How often and when Desktop Collections opened an app, and a daily total for the last 30 days. App paths are stored as fingerprints. The macOS file also contains the names of the apps. |
| Log (macOS) | App and collection names, desktops, file paths of apps and error messages. Never links or window titles. |

| | macOS | Linux |
| --- | --- | --- |
| Settings | `~/Library/Application Support/Desktop Collections/` | `~/.config/desktop-collections/` |
| Activity | in the same folder | `~/.local/state/desktop-collections/` |
| Log | `~/Library/Logs/Desktop Collections/` | messages in the system journal |

You can turn off activity, delete single apps from it or clear it on the Activity page.

## What it reads while it runs

To show and switch apps, it reads your displays, desktops, running apps, windows and window titles. To tell apart copies of an app made with Parall, the macOS app also looks at the arguments of their processes and keeps only which copy it is. None of this is stored or sent.

## When it goes online

Only to look for updates, and only if you turn on automatic updates or start a check yourself. It then asks GitHub for the list of versions and downloads a new one. GitHub sees your IP address, as with every visit, but nothing about you or your apps.

Links that you open go to your browser or app, which follow their own privacy rules.

## What it asks for on macOS

| Permission | Why |
| --- | --- |
| Accessibility | Notice the shortcuts, bring windows to the front and add desktops in Mission Control. Key presses are neither stored nor sent. |
| Automation | Hand a link to the right copy if an app is open twice, for example with Parall. macOS asks only then. |
| Login item | Start when you log in, if you want that |
| Default app for web links, web pages, and links to VS Code, VSCodium and Cursor | Only if you turn on these links. Turning them off gives them back to the previous app. |

## Delete everything

- **macOS:** General > Factory Reset. If you remove the app, also delete its entries under System Settings > Privacy & Security.
- **Linux:** run `desktop-collections-setup uninstall`, then delete the two folders above.
