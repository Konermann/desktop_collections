# How the macOS app works

`AppCoordinator` creates every part of the app and holds them together. Each part does one job and reaches the others through it.

## From Option+Tab to the other desktop

```mermaid
flowchart LR
    key["Shortcut"] --> discover["Which apps run?<br/>Discovery"]
    discover --> rows["One row per collection<br/>SwitcherModelBuilder"]
    rows --> draw["Panel on screen<br/>Layout, Rendering"]
    discover -.->|in the background| place["Where are their windows?<br/>Placement"]
    place -.->|colors and labels| draw
    draw --> choose["Selection<br/>Input, Search"]
    choose --> go["Bring the app to the front,<br/>then switch the other displays<br/>Activation"]
```

The switcher has to appear at once, so opening it never waits for slow questions to macOS. The list of running apps (`RegularApplicationList`), icons (`SwitcherIconCache`) and window positions are kept ready and are checked again in the background.

After a choice, `SwitcherTransitionController` first activates the app. macOS then shows the desktop with its window. All other displays get the desktops of the collection from `SpaceSwitcher`.

## Where to find what

All paths are below `macos/Sources/DesktopCollections/`.

| Folder | Job | Start with |
| --- | --- | --- |
| `App` | Start, menu bar item, quitting | `AppCoordinator` |
| `Collections` | Settings page, adding and switching collections | `CollectionActionsController` |
| `Switcher` | Everything around Option+Tab, one folder per step in the picture above | `SwitcherCoordinator` |
| `Switcher/Assignment` | Settings page that decides where apps appear | `SwitcherAssignmentRowsController` |
| `Spaces` | Reading and switching the desktops of macOS | `SpaceService`, `SpaceSwitcher` |
| `Links` | Checking links, finding the visible collection and handing links to an app | `IncomingURLCoordinator`, `IncomingLinkPolicy` |
| `Settings` | Settings file, settings window, shortcuts page | `SettingsService` |
| `Statistics` | Counting opened apps | `UsageStatisticsController` |
| `System` | Shortcuts, login item, General page, session changes | `HotKeyCoordinator`, `SystemController` |
| `Updates` | Optional updates | `UpdateController` |
| `Shared` | Models, file access, log, views | `Models.swift` |

`SettingsService` holds the only copy of the settings. Change them there and call `saveSettings()`.

Names tell what a type may do. A *Policy*, *Planner*, *Builder* or *Formatter* only calculates, so tests can check it without a screen. A *Controller* or *Service* talks to macOS or changes something.

## Which app is which

Two apps can look the same to macOS, for example two copies of Firefox made with Parall. The rules in `Switcher/Identity`:

1. An app is identified by the path of its bundle. The bundle identifier and the name are only aliases.
2. An alias counts only if exactly one app matches. Otherwise the app stays unassigned, because a wrong guess would open the wrong profile.
3. A copy made with Parall is recognized by markers in the arguments of its process. Only the resulting identifier is kept, never the arguments.
4. If two processes still have the same identity, each gets a temporary one that contains its process number. It is not valid after a restart.
5. A window belongs to the process that owns it. One app can therefore have windows on several desktops.

## Interfaces that Apple does not document

macOS has no public way to ask which desktop a window is on. `Spaces/HammerspoonSpaces.swift` contains all such calls and looks them up at run time. If one disappears in a macOS update, the app keeps running without that information.

Switching does not need them: `SpaceSwitcher` sends the *Switch to Desktop* shortcuts of macOS. Adding and removing desktops operates Mission Control through Accessibility.

## Threads

Controllers and views run on the main thread. Work that has to wait for macOS or the disk runs on a private queue of the type that needs it and reports back to the main thread: window positions, icons, files, Mission Control and Apple Events.

The monitor for Control+Option+number (`DirectCollectionHotKeyMonitor`) sees every key press before other apps do. It has its own thread, because a delay there would slow down typing everywhere.
