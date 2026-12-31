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

The switcher has to appear at once, so opening it never waits for slow questions to macOS. The list of running apps (`RunningApplicationList`), icons (`SwitcherIconCache`) and window positions are kept ready and are checked again in the background. Each name and title is drawn once and then shown as a picture (`SwitcherText`), because labels took macOS longer than everything else in the switcher.

After a pause, the processor needs some milliseconds to get fast again, so a key press should draw nothing. `SwitcherPreparation` fills the hidden panel whenever something has changed. While the switcher is open, it also draws the rows that are one key away, each in a `SwitcherScene` of its own. The key only shows what is there. The usual way of drawing follows right after it and corrects what has changed unnoticed. Whatever changes the look of the closed switcher therefore has to call `contentDidChange()`.

Some seconds after the last change, the closed switcher rests. It keeps the views and pictures that it opens with, and frees the views of the other rows. The other pictures of icons and texts stay in a `PictureCache`, but macOS may take their memory at any time. So nobody may show a picture from there without asking for it again.

macOS keeps the focus in a password field when another app asks for it. `SwitcherFocus` knows the exception.

After a choice, `SwitcherTransitionController` first activates the app. macOS then shows the desktop with its window. All other displays get the desktops of the collection from `SpaceSwitcher`.

## Where to find what

All paths are below `macos/Sources/DesktopCollections/`.

| Folder | Job | Start with |
| --- | --- | --- |
| `App` | Start, menu bar item, quitting | `AppCoordinator` |
| `Collections` | Adding and switching collections, which desktops they have, and the pages Collections and Desktops | `CollectionActionsController`, `CollectionDesktops` |
| `Collections/Bubbles` | The bubbles with the apps of each collection | `BubblesView`, `BubbleScene`, `BubbleLayout` |
| `Switcher` | Everything around Option+Tab, one folder per step in the picture above | `SwitcherCoordinator` |
| `Switcher/Settings` | Switcher page, and the small switcher that stays above it and above the bubbles. The real code draws it, with the sizes from `SmallSwitcherLayout`. | `SwitcherPageModel`, `SwitcherPreviewRenderer` |
| `Spaces` | Reading and switching the desktops of macOS | `SpaceService`, `SpaceSwitcher` |
| `Links` | Checking links, finding the visible collection and handing links to an app | `IncomingURLCoordinator`, `IncomingLinkPolicy` |
| `Onboarding` | Welcome window | `OnboardingCoordinator` |
| `Settings` | Settings file, settings window, General page, and the apps that have a place from the start | `SettingsService`, `SettingsWindowCoordinator` |
| `Settings/Shortcuts` | Shortcuts page. `KeyboardPlan` knows where the keys of the drawn keyboard are, and `KeyboardModel` which of them are lit. | `ShortcutSettingsController` |
| `Settings/Apps` | Apps with their options, used by several pages | `AppSettingsController` |
| `Settings/Motion` | The panel with sliders for all animations | `MotionSettingsController` |
| `Statistics` | Counting opened apps, and the Activity page. `ActivityJournal` keeps a line for each one, `ActivitySummary` calculates all charts from them. | `UsageStatisticsController` |
| `System` | Shortcuts, login item, resets, session changes, and the move into Applications | `HotKeyCoordinator`, `SystemController`, `RelocationController` |
| `Updates` | Optional updates | `UpdateController` |
| `Shared` | Models, file access, log, parts of the settings pages, and the moving pictures of the options | `Models.swift`, `UI/SettingsViews.swift` |

`SettingsService` holds the only copy of the settings. Change them there and call `saveSettings()`.

A settings page is a SwiftUI view with a model. The model turns the settings into a plain `State` when the page opens or something changes, and hands clicks to the controller that owns the setting. The view contains no rules.

Most of the time the app only waits for a shortcut, so it should need little memory then. `SettingsWindowCoordinator` lets go of the window and all pages half a minute after they were closed. Nothing else may hold on to them. Pictures in the switcher come from `SharedPicture`, because macOS copies all others.

Names tell what a type may do. A *Policy*, *Planner*, *Builder* or *Formatter* only calculates, so tests can check it without a screen. A *Controller* or *Service* talks to macOS or changes something.

## How the settings move

`Shared/UI/Motion/Motion.swift` is the only place with curves and times. A view names the kind of its movement, for example `Motion.follow(.highlight)`, so that the sliders on the page Diagnostics change everything at once.

Views that react to the pointer keep that to themselves. If it reached the model of a page, every move of the pointer would draw the whole page again. `PointedRow.swift` moves the highlight of a box from row to row.

While a page scrolls, nothing reacts to the pointer. So views use `onHoverAtRest` from `Scrolling.swift` instead of `onHover`. The same file keeps macOS from drawing the pointer again at every step, which can take longer than the page itself.

## How the bubbles work

[The rules](../../shared/specs/settings.md) are the same in both apps. Each step has a type of its own, and all but the last one only calculate:

1. `BubbleContent` turns the settings into bubbles and apps.
2. `BubbleLayout` finds a place for everything. Each bubble has a disc for its own apps, and apps that several bubbles share have another one that touches all of them. `DiscSolver` pushes the discs apart until none is where it should not be, and keeps the ways to shared apps free. `BubbleArrangement` knows which icons and names go along with which disc.
3. `BubbleMotion` knows where everything is at any moment while apps change their places.
4. `BubblePhysics` moves the discs. It only knows how far each one is away from its place and how fast it is, so at rest everything is exactly where `BubbleLayout` has put it. A new place for a disc becomes such a distance, and a critically damped spring closes it.
5. `BubbleScene` puts all of this together for one moment, and `BubbleCloud` describes the outline around all discs of a bubble in a few numbers.
6. `CloudRenderer` hands these numbers to the graphics card, which calculates every pixel of the glass (`CloudShader`). The processor has almost nothing to do with it.

`FrameClock` asks for 20 pictures per second while the outlines only float, for up to 120 while something moves, and for none while the window is not in use.

The pictures of the options (`Shared/UI/Pictures`) are functions of time as well. So one picture can stand still, play or be tested.

## Which app is which

Two apps can look the same to macOS, for example two copies of Firefox made with Parall. The rules in `Switcher/Identity`:

1. An app is identified by the path of its bundle. The bundle identifier and the name are only aliases.
2. An alias counts only if exactly one app matches. Otherwise the app stays unassigned, because a wrong guess would open the wrong profile.
3. A copy made with Parall is recognized by markers in the arguments of its process. Only the resulting identifier is kept, never the arguments.
4. If two processes still have the same identity, each gets a temporary one that contains its process number. It is not valid after a restart. A link goes to the one with the usual data, not to one that was started with a data folder of its own.
5. A browser that a tool runs without a window never counts as open, even if macOS lists it with a Dock icon.
6. A window belongs to the process that owns it. One app can therefore have windows on several desktops.

## Which desktop belongs to which collection

The settings store desktop numbers, because the shortcuts of macOS need them. But macOS counts across all displays, so one more desktop on the first display changes the numbers on the second. While the app runs, it also knows the Space behind each number:

- `CollectionDesktops` moves the numbers along whenever macOS counts differently, so every collection stays with its Spaces. It also decides which desktop is free and which one goes together with a collection. It only calculates.
- `CollectionDesktopsController` adds and removes desktops, one change after the other.
- `DesktopChanger` operates Mission Control for this and waits until macOS is done.

## What happens to a link

macOS sends every link to this app once it is the default app for them. `IncomingURLCoordinator` keeps the links in a queue, remembers which collection was visible when each one came, and opens one after the other:

1. `LinkBrowserResolver` or `CodeEditorResolver` chooses the app for this collection.
2. If the app does not run, `ApplicationLinkLauncher` starts it with the link. A copy made with Parall is only a small app that starts the original and passes on its arguments. So a browser gets the link as an argument. An editor would take that for a file and gets the link once it runs. A Chrome that runs without a window, for example for a web app, counts as not running, but gets the link without a second start.
3. If the app runs, `AppleEventURLDeliveryService` hands over the link through `NSWorkspace`, as all other apps do. macOS finds the process by the path of its app. If several run, for example copies made with Parall or a Chrome that a tool controls, the right one gets an Apple event with its process number. For links, files and *reopen*, macOS allows this without a permission. Should it ever refuse, the app asks the user.
4. An app with a window for each collection needs the right window in front. `LinkDeliveryPipelinePolicy` decides which one that is, and whether the desktops have to change.

If a step fails, the previous default app gets the link. If that fails too, `LinkAlertController` tells the user.

## Interfaces that Apple does not document

macOS has no public way to ask which desktop a window is on. `Spaces/HammerspoonSpaces.swift` contains all such calls and looks them up at run time. If one disappears in a macOS update, the app keeps running without that information.

`SpaceSwitcher` switches desktops by pressing the *Switch to Desktop* shortcuts of macOS. `DesktopShortcuts` knows their keys and turns them on, both in the window server and in the settings of macOS, where they survive the next login. If macOS no longer allows that, `SettingsGuide` shows the user where to do it. Adding and removing desktops operates Mission Control through Accessibility.

## How the app gets into Applications

`scripts/create_disk_image.sh` puts the app into a disk image. Its window comes from `Resources/DiskImage/`, drawn by `Tools/Screenshots/DiskImageScene.swift`, and from `scripts/disk_image_layout.py`, which writes the places of the icons in the format of the Finder. So a release needs neither a screen nor a permission for the Finder.

Some people open the app right on the disk image, and macOS runs a download from a hidden place until somebody has moved it with the Finder. The app can neither update itself nor start at login from there. `Relocation` notices both, and `RelocationController` offers to move the app before anything else happens. `scripts/check_disk_image.sh` drags and opens the app like a new user, on the Macs of GitHub.

## Threads

Controllers and views run on the main thread. Work that has to wait for macOS or the disk runs on a private queue of the type that needs it and reports back to the main thread: window positions, icons, files, Mission Control and Apple Events.

The monitor for Control+Option+number (`DirectCollectionHotKeyMonitor`) sees every key press before other apps do. It has its own thread, because a delay there would slow down typing everywhere.
