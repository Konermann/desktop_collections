<div align="center">

<img src="shared/assets/icon.svg" width="84" alt="">

# Desktop Collections

**The app switcher that knows what you are working on**

Every project gets its own apps and desktops.<br>
One shortcut brings them back, on all your displays.

[Install](#install) · [What it does](#what-it-does) · [Keys](#same-keys-on-mac-and-linux) · [Compare](#how-it-compares) · [Benchmarks](#benchmarks) · [Find your way](#find-your-way)

<img src="docs/images/demo.webp" width="880" alt="Animation: the switcher opens over the Work desktop, jumps to Quick Access with the Command key, shows the Study and Personal collections, finds Firefox after typing f, i, r and slides to the Study desktop.">

</div>

## Install

| [Download for macOS](https://github.com/Konermann/desktop_collections/releases/download/macos-v0.3.0/Desktop-Collections-macos-0.3.0-arm64.dmg) | [Download for Linux](https://github.com/Konermann/desktop_collections/releases/download/linux-v0.3.0/desktop-collections-linux-0.3.0-x86_64.run) |
| :---: | :---: |
| ![The app on its way into the folder Applications](docs/images/install-mac.jpg) | ![KDE asks whether to launch the file](docs/images/install-linux.jpg) |
| Open it and drag the app into Applications. | Double-click it, then choose **Launch** and **Continue**. |
| macOS 13 or newer, Apple silicon | KDE Plasma 6 on Wayland, x86-64 |

Or in a terminal, on both systems:

```sh
curl -fsSL https://raw.githubusercontent.com/Konermann/desktop_collections/main/install.sh | sh
```

Or with Homebrew on a Mac:

```sh
brew install --cask konermann/tap/desktop-collections
```

Apple has not notarized the Mac app. After a download or Homebrew, macOS therefore blocks its first start: choose **Done**, then **Open Anyway** in System Settings > Privacy & Security.

The app guides you through the setup. Then press <kbd>Option</kbd> <kbd>Tab</kbd>, or <kbd>Meta</kbd> <kbd>Tab</kbd> on Linux.

## What it does

Robin works part time as a developer, studies, and has a life outside of both. In Desktop Collections, that is three **collections**: Work, Study and Personal.

### Switch the project, not twelve windows

Robin picks Study on the monitor. Both displays change together, and nothing has to be closed.

<img src="docs/images/displays.jpg" alt="Left: a laptop and a monitor show the Work desktops while Study is selected in the switcher. Right: both show the Study desktops.">

### See the apps that matter now

The current collection is large, the others wait above and below. Apps used all the time sit in **Quick Access** at the top, one press of <kbd>Command</kbd> away. Icons can grow with use.

<img src="docs/images/switcher.jpg" alt="The switcher over a desktop with a browser and a chat: Quick Access at the top, Work in the middle, Personal and Study around it.">

### Links stay in their project

Your browser has a window for every collection, whether you use Firefox, Chrome or Safari. A link opens in the collection where you clicked it, no matter if it was in a mail, a chat, the terminal or a folder, and if it leads to a website or a page on your computer.

<img src="docs/images/links.jpg" alt="Left: a link in a mail on the Work desktop opens in the Firefox window next to it. Right: a link in a PDF on the Study desktop opens in the Firefox window of Study.">

You can also give each collection its own browser and its own editor. The same `vscode://` or `cursor://` link then opens in VS Code at work and in Cursor at home.

### Know where every window is

| <img src="docs/images/tile-red.png" height="200" alt="VS Code in a red frame"> | <img src="docs/images/tile-green.png" height="200" alt="WhatsApp in a green frame"> | <img src="docs/images/tile-blue.png" height="200" alt="Notes in a blue frame"> |
| :---: | :---: | :---: |
| **Red: open elsewhere** | **Green: a guest** | **Blue: always at hand** |
| VS Code belongs to Work, but its window is in Study. Choose it to go there. | WhatsApp belongs to Personal, but its window is right here. | A running Quick Access app. A line leads to its window in this collection. |

### Find anything by typing

A letter or two narrows it down. Red results say which collection they take you to.

<p align="center"><img src="docs/images/search.jpg" width="520" alt="Typing fi shows Finder here, Firefox in Study and Safari in Personal."></p>

### Sort your apps by dragging them

Every collection is a bubble. Drag an app into another one to move it, or hold <kbd>Command</kbd> (<kbd>Ctrl</kbd> on Linux) to keep it in both. Where bubbles overlap, they share an app. The small switcher at the top shows right away what you get.

The bubbles themselves move as well: drag or throw them, and the others make room. Open apps that you have not sorted yet wait in a row of their own above the first collection.

<img src="docs/images/settings-collections.jpg" alt="The settings: a small switcher, and below it bubbles for Work, Study, Personal, Quick Access and Only in search. Zoom is where Work and Study overlap, Music is where Personal and Quick Access overlap.">

### See where your day goes

When did you open which app, and where did you go from there? Click a day, an hour, an app or a collection, and all charts show only that. The numbers never leave your computer.

<p align="center"><img src="docs/images/settings-activity.jpg" width="640" alt="The statistics: columns for the last 30 days in the colors of the collections, a week with darker and lighter hours, the most used apps, and a ring of apps with lines between them."></p>

## Same keys on Mac and Linux

It is the same switcher on both systems. The keys have other names, but the same place on the keyboard, so you learn them once.

<img src="docs/images/keys.jpg" alt="Two keyboards. Option and Tab on a Mac, Meta and Tab on Linux open the switcher. Command on a Mac, Alt on Linux goes to Quick Access. Both pairs are in the same place.">

| Key | What happens |
| --- | --- |
| <kbd>Option</kbd> <kbd>Tab</kbd> · Linux: <kbd>Meta</kbd> <kbd>Tab</kbd> | Open the switcher. It stays open until you choose. |
| <kbd>Command</kbd> · Linux: <kbd>Alt</kbd> | Go to Quick Access. <kbd>Option</kbd> or <kbd>Ctrl</kbd> goes back. |
| <kbd>Tab</kbd> <kbd>←</kbd> <kbd>→</kbd> or <kbd>1</kbd> to <kbd>9</kbd> | Select an app |
| <kbd>↑</kbd> <kbd>↓</kbd> | Look into another collection |
| Any letter | Search |
| <kbd>Return</kbd> or a click | Go there |
| <kbd>Esc</kbd> | Stay where you are |

More shortcuts jump straight to a collection. You can change most of them in the settings.

## Features

| | macOS | Linux |
| --- | :---: | :---: |
| Collections that switch the desktops of all displays | ✅ | ✅ |
| Desktops added and removed together with your collections, if you want that | ✅ | ✅ |
| Quick Access, hidden apps, and apps that only a search finds | ✅ | ✅ |
| Search across all collections | ✅ | ✅ |
| Colors and words for windows in another collection | ✅ | ✅ |
| A separate window in each collection for browsers and file managers | ✅ | ✅ |
| Links and local web pages that open in the browser of the collection | ✅ | ✅ |
| VS Code, VSCodium and Cursor links that open in the editor of the collection | ✅ | ✅ |
| Copies of an app with the same name kept apart, for example made with [Parall](https://parall.app) | ✅ | if each has its own desktop entry |
| Icon sizes that follow use or the free space | ✅ | ✅ |
| Statistics by day, hour, app and collection, only on your computer | ✅ | ✅ |
| Your own keyboard drawn in the settings, with the keys of each shortcut | ✅ | ✅ |
| Automatic updates, off by default | ✅ | ✅ |
| Move a window to its own desktop from the switcher | macOS does not allow it | ✅ |

## How it compares

With other app switchers:

| | Desktop Collections | Command+Tab | [AltTab](https://alt-tab.app) | [Contexts](https://contexts.co) | [Witch](https://manytricks.com/witch) |
| --- | :---: | :---: | :---: | :---: | :---: |
| Groups apps by project | ✅ | no | no | no | no |
| Switches the desktops of all displays | ✅ | no | no | no | no |
| Links to websites, VS Code and Cursor follow the project | ✅ | no | no | no | no |
| Shows where a window is | ✅ | no | ✅ | ✅ | ✅ |
| Search by typing | ✅ | no | Pro | ✅ | ✅ |
| Window previews | no | no | ✅ | no | ✅ |
| Close or quit apps | no | ✅ | ✅ | ✅ | ✅ |
| Runs on | macOS, KDE Plasma | macOS | macOS | macOS | macOS |
| Price | free, MIT | part of macOS | free, GPL · Pro $9.99 | $9.99 | $14 |

With window managers that have workspaces:

| | Desktop Collections | [AeroSpace](https://github.com/nikitabobko/AeroSpace) | [yabai](https://github.com/asmvik/yabai) | [FlashSpace](https://github.com/wojciech-kulik/FlashSpace) |
| --- | :---: | :---: | :---: | :---: |
| Groups apps by project | ✅ | ✅ | ✅ | ✅ |
| Switches the desktops of all displays | ✅ | no | no | optional |
| Links to websites, VS Code and Cursor follow the project | ✅ | no | no | no |
| A switcher that shows and finds all apps | ✅ | no | no | workspaces only |
| A window of the same app in each project | ✅ | ✅ | ✅ | no |
| Arranges windows side by side | no | ✅ | ✅ | no |
| Uses the desktops of the system | ✅ | no | ✅ | no |
| Works without changes to system protection | ✅ | ✅ | not all features | ✅ |
| Set up in | a window | a text file | a text file | a window |
| Runs on | macOS, KDE Plasma | macOS | macOS | macOS |
| Price | free, MIT | free, MIT | free, MIT | free, GPL |

<sub>From the product pages in December 2026. "No" means that the page does not mention it. The Task Switcher of KDE Plasma can filter windows by desktop, activity and display.</sub>

If you want live window previews, choose AltTab. If you want your windows arranged for you, choose AeroSpace or yabai.

## Benchmarks

<!-- benchmarks:start -->
| Action | macOS | Linux |
| --- | ---: | ---: |
| Open the switcher | 1.8 ms | 2.4 ms |
| Select the next app | 0.8 ms | 2.0 ms |
| Show the next collection | 0.3 ms | 2.4 ms |
| Type a search letter | 6.5 ms | 2.5 ms |

<sub>Median time from the input to the finished picture with 9 collections, 40 apps, 90 windows, 2 displays. One frame at 60 Hz takes 16.7 ms. macOS 0.3.0: Apple M4 Pro, macOS 26.6; Linux 0.3.0: AMD Ryzen 9 7950X3D, NVIDIA GeForce RTX 3070 Ti, Fedora Linux 45, Plasma 6.8.4.</sub>
<!-- benchmarks:end -->

Measure your own computer with `python3 scripts/update_benchmarks.py`. It runs the real switcher, stores the numbers in [`benchmarks/results.json`](benchmarks/results.json) and writes this table from them.

## Private by design

No account, no analytics, no ads. Your collections and statistics stay on your computer, and the app goes online only to look for updates, if you want that. [What is stored and why](PRIVACY.md)

## Find your way

For people and coding agents alike:

| You want to | Read |
| --- | --- |
| set up and use the app | [macOS guide](macos/docs/user-guide.md) · [Linux guide](linux/docs/user-guide.md) |
| understand the code | [macOS architecture](macos/docs/architecture.md) · [Linux architecture](linux/docs/architecture.md) |
| know the exact rules both apps follow | [Specifications](shared/specs/) and their [test cases](shared/fixtures/) |
| change something | [Contributing](CONTRIBUTING.md) · [rules for agents](AGENTS.md) |
| see what changed | [macOS changelog](macos/CHANGELOG.md) · [Linux changelog](linux/CHANGELOG.md) |
| publish a release | [Releasing](docs/releasing.md) |
| report a security problem | [Security](SECURITY.md) |

[MIT License](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md) · The pictures show the real switcher on a drawn desktop. App names and icons belong to their owners.
