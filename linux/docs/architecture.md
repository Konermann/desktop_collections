# How the Linux app works

One program contains everything. The **window thread** draws the switcher and the settings with [GPUI](https://github.com/zed-industries/gpui). The **controller** has its own thread, knows the state and decides what happens. They only exchange the messages in `platform.rs`: `UiCommand` for what the user did, `Event` for what to show.

## From Meta+Tab to the other desktop

```mermaid
flowchart LR
    kde["Windows, desktops, displays<br/>kwin.rs"] -->|every change| rows["One row per collection<br/>model.rs"]
    key["Shortcut<br/>shortcuts.rs"] --> open["Open the switcher<br/>controller.rs"]
    rows -.->|ready before you need them| open
    open --> draw["Panel on screen<br/>overlay.rs"]
    draw -->|each key| choose["Selection, search<br/>controller.rs"]
    choose --> go["Switch the desktops,<br/>then focus the window<br/>or start the app"]
```

The switcher has to appear at once, so nothing is asked when it opens. KWin reports every change, and the controller keeps the rows up to date in the background. The surface on the screen also survives closing: opening it again only gives it a new place.

While the switcher is open, KWin leaves all shortcuts to it. Otherwise the Meta key would open the application menu.

After a choice, the controller sends the request to KWin and waits for the answer. If it does not come in time, a message says what did not work.

## Where to find what

| Path below `linux/` | Job |
| --- | --- |
| `src/main.rs` | Start, options of the program, opening and closing the two windows |
| `src/platform.rs` | The messages between window thread and controller |
| `src/overlay.rs` | The switcher, also the small one in the settings |
| `src/layout.rs` | Sizes and places in the switcher. It only calculates. |
| `src/motion.rs` | The curves and times of all animations. The sliders on the page Diagnostics change them. |
| `src/settings/` | The settings and the welcome window, with one file for each page. `widgets.rs` has the controls that all pages share. |
| `src/settings/bubbles/` | The bubbles with the apps of each collection |
| `src/settings/pictures/` | The moving pictures of the options |
| `src/settings/keyboard/` | The drawn keyboard on the page Shortcuts. `plan.rs` knows where the keys are, `actions.rs` which of them are lit, and `keycap.rs` paints one. |
| `src/settings/activity/` | The page Activity. `summary.rs` calculates what its charts show. |
| `src/settings/lively/` | Lets everything react to the pointer |
| `src/activity.rs` | What is known about opened apps, for both threads |
| `src/style.rs`, `src/icons.rs` | Colors, font and pictures of apps |
| `src/backend/controller.rs` | The state and everything that happens to it |
| `src/backend/model.rs` | Rows, colors, search, and which window belongs to which app. It only calculates. |
| `src/backend/kwin.rs` | Windows, virtual desktops and displays |
| `src/backend/shortcuts.rs` | Global shortcuts |
| `src/backend/dbus_service.rs` | Single instance, tray icon, notifications, light or dark |
| `src/backend/desktop_entries.rs` | Finding apps and what starts them |
| `src/backend/links.rs` | Checking links and choosing an app for them |
| `src/backend/delivery.rs` | Starting apps, and the next one if the first cannot open a link |
| `src/backend/preferences.rs` | Files with settings and counts, and the thread that saves them |
| `src/backend/journal.rs` | A line for each opened app |
| `src/backend/starting_apps.rs` | The apps that have a place from the start |
| `src/backend/steps.rs` | What Ctrl+Z takes back in the settings |
| `src/bin/installer.rs` | The download for a double-click: a small program with the release archive behind it. It unpacks the archive and starts the `install.sh` in it. |
| `setup.py` | Install, update, remove, start at login, become the default app for links |
| `assets/fonts/` | The font Inter, with only the characters that the app needs |
| `vendor/` | Changed copies of two GPUI crates. Their READMEs list the changes. |

The settings and the welcome window call `setup.py` for everything that changes files outside of the app's own folders. So the same code can undo it, also without the app.

## Why both apps look the same

The Linux app shares no code with the Mac app, but it follows the same rules: [what the switcher shows](../../shared/specs/switcher-and-search.md) and the [test cases for its sizes](../../shared/fixtures/switcher-layout-cases.json). `layout.rs` calculates these sizes, and `style.rs` has the colors of macOS. The app brings its own font, because the usual font of KDE has other widths.

KWin blurs what is behind the switcher. GPUI can only blur a whole window, so `vendor/gpui_platform_linux` has a function for the rounded panel. If the compositor cannot blur, the panel is less transparent.

The small switcher above the pages *Collections* and *Switcher* is a view of its own (`settings/preview.rs`). Most of the work on these pages is to draw it, so it is drawn again only if something really changes, and options show their effect only when the pointer rests on them. It has a layout of its own (`Layout::small`), because the text of a scaled one would be too small. When it changes, the old and the new picture are in the window for a moment, and each one fades on its own.

## How the settings follow the pointer

GPUI draws a page again if anything on it changes, which takes far too long for each move of the pointer. So the pages only leave marks in their picture: rectangles that nobody can see, whose color says for example "this row leans". Right before a picture is shown, `vendor/gpui_platform_linux` passes a copy of it to `settings/lively/effects.rs`. The effect finds the marks, colors the row below the pointer and moves whatever leans. The page itself stays as it is.

Some areas have to tell the page that the pointer is there, for example an hour in a chart. They use `settings/lively/resting.rs` instead of `on_hover` from GPUI, so they hear nothing while the page scrolls or after the pointer has left the window. `settings/lively/wheel.rs` turns each step of a mouse wheel into many small ones, so every page glides.

Parts that change on their own, such as a moving picture, are views of their own. `embed` in `settings/mod.rs` keeps the picture of such a view until it changes. But if GPUI draws a view again, it also draws all views inside of it again. So whatever lies around a moving part goes in with `put` instead.

## How the bubbles work

[The rules](../../shared/specs/settings.md) are the same in both apps. In `settings/bubbles/`, only `mod.rs` and `drawing.rs` need a window. All others only calculate, so tests can check them:

1. `content.rs` turns the settings into bubbles and apps.
2. `layout.rs` finds a place for everything. Each bubble has a disc for its own apps, and apps that several bubbles share have another one that touches all of them. `solver.rs` pushes the discs apart until none is where it should not be, and keeps the ways to shared apps free. `arrangement.rs` knows which icons and names go along with which disc.
3. `motion.rs` knows where everything is at any moment while apps change their places.
4. `physics.rs` moves the discs. It only knows how far each one is away from its place and how fast it is, so at rest everything is exactly where the layout has put it. A new place for a disc becomes such a distance, and a critically damped spring closes it.
5. `scene.rs` puts all of this together for one moment, and `cloud.rs` describes the outline around all discs of a bubble in a few numbers.
6. `drawing.rs` draws each icon, name and button once, where it rests, and leaves a mark for it. `stage.rs` tells the effects how far away from there each of them is right now, so nobody has to draw the page again while something moves.
7. The effects also pass on the numbers of the outlines. The graphics card calculates every pixel of the glass with them (`bubbles.wgsl`).

There are up to 120 pictures per second while something moves, 20 while the outlines only float, and none while the window is not in use or if animations are off in the settings of KDE. Without a graphics card, the outlines stand still.

The pictures of the options (`settings/pictures/`) are functions of time as well. So one picture can stand still, play or be tested.

## Which app is which

KWin gives each window an identifier, and installed apps are described by `.desktop` files. The first rule that fits decides:

1. The user has set *Identifier of its windows* for exactly one app.
2. There is a `.desktop` file with the name of the identifier.
3. Exactly one `.desktop` file has it as its name or as `StartupWMClass`, if capital letters do not count.
4. Otherwise the window counts as an app of its own, because a wrong guess would open the wrong app.

## What happens to a link

KDE starts this app with `--route` and the link. If the app runs already, it gets the link over D-Bus, and the new process ends.

The controller keeps the link until an app was started with it. If the screen gets locked before that, the link goes back to the queue. If a desktop or a window does not do what it should, the app gets the link anyway. Before the controller ends, it opens all links that still wait. A click in this moment finds the bus name still taken but nobody who takes the link, so the new process waits and becomes the app.

A browser that runs already opens a link in the window that was used last, and this can be in another collection. So the controller first focuses the window in this collection and then sends the link. If there is none, the browser has to open a new one here. Browsers based on Chrome do both in one step with `--new-window` and the link. Otherwise an empty window would stay behind.

If a browser cannot start, or if it ends with an error within three seconds, `delivery.rs` gives the link to the previous browser. The same way opens links if KWin does not answer, or if there is no Wayland at all.

## Interfaces of KDE

The app uses the same interfaces as the KDE panel. KDE does not promise to keep them, but KWin still offers older versions of each. The files in `protocols/` describe the versions that the app knows, and the code only uses what the running KWin has. The older versions in Plasma 6.0 and later are supported as well, but without a separate desktop for each display. The tests use the app on Plasma 6.8 and 6.3.

Before Plasma 6.8, KWin shows its windows only to programs that ask for it in their `.desktop` file, with `X-KDE-Wayland-Interfaces`. `setup.py` writes this line into every `.desktop` file of the app. A program that is not installed never gets ready there.

| Interface | Used for |
| --- | --- |
| `org_kde_plasma_window_management` | List, focus and move windows |
| `org_kde_plasma_virtual_desktop_management` | List, switch, create and remove desktops |
| `kde_output_device_registry_v2`, `kde_output_order_v1` | Displays, their scale and order |
| `zwlr_layer_shell_v1` | The panel, and invisible areas that notice clicks on other displays |
| `ext_background_effect_manager_v1`, before that `org_kde_kwin_blur_manager` | The blurred background of the panel |
| `org.kde.kglobalaccel` (D-Bus) | Global shortcuts |
| `org.kde.ActivityManager`, `org.freedesktop.ScreenSaver` (D-Bus) | Current activity and lock screen |

## Threads

The window thread never waits for KDE or the disk. The controller handles one message after the other, so its state needs no locks. Threads for KWin, shortcuts and D-Bus wait for news and pass them on to it. Starting apps, reading the list of apps, writing files and running `setup.py` happen on short-lived threads that report back.

## Build and test

Fedora 45 is the reference system. The build needs these packages:

```sh
sudo dnf install rust cargo rustfmt clippy gcc pkgconf-pkg-config wayland-devel fontconfig-devel vulkan-loader-devel libxkbcommon-devel libxcb-devel
```

On another system, or to keep yours clean, install them into a Toolbx container instead. The scripts find it by its name when `cargo` is missing outside. `DC_TOOLBOX` changes the name.

```sh
toolbox create --distro fedora --release 45 desktop-collections-dev
```

| Command | What it does |
| --- | --- |
| `bash linux/scripts/check_quality.sh` | Everything that GitHub checks: format, licenses, lints, build, unit tests |
| `linux/scripts/cargo.sh test --manifest-path linux/Cargo.toml --locked` | Only the unit tests |
| `python3 linux/tests/gui_test.py` | Uses the app with real key presses: switch, search, move a window, open a link, change settings, restart |
| `python3 linux/tests/links_test.py` | Clicks links and web pages, which KDE hands to the app, and checks where they arrive |
| `python3 linux/tests/chrome_test.py` | Starts and uses a program that behaves like Chrome, which hands each start to the running one |
| `python3 linux/tests/install_test.py` | Opens the packed installer, answers the question of KDE and waits for the welcome window. `linux/scripts/package_release.sh` packs it. |
| `bash linux/scripts/test_on_debian.sh` | Runs these tests in a container with the older Plasma 6.3 |
| `sh linux/scripts/capture_previews.sh` | Takes the pictures of the [guide](user-guide.md) again |
| `python3 linux/scripts/benchmark.py` | Measures how long the switcher takes |
| `./linux/rebuild.sh` | Installs the app for your user and restarts it |

Only the last command changes your desktop. The seven before it start a second KWin without a screen, in a sandbox with an empty home folder and no network. They need Plasma 6 and Bubblewrap, PyGObject for the links and Spectacle for the pictures, so run them outside of the container after a build. The test on Debian needs only Podman or Docker.

To look at a certain situation, change the invented desktop in `scripts/preview_story.py` and take the pictures.

A release has to start on older systems than the one it was built on. `check_quality.sh` therefore refuses a program that needs a newer glibc than 2.39. `src/math.rs` shows what to do then.

Numbers are only in [`benchmarks/results.json`](../../benchmarks/results.json), and [Releasing](../../docs/releasing.md#benchmark-numbers) says how to replace them.
