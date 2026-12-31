# macOS app

Swift, AppKit and SwiftUI for Apple silicon and macOS 13 or newer. There is no Xcode project and no package manager: the scripts compile all sources with `swiftc`.

[`docs/architecture.md`](docs/architecture.md) explains how the parts work together and where to find them.

## Rules

- `AppDelegate` only forwards system events. Behavior belongs to the controller that owns it, never into an extension of `AppDelegate`.
- A Swift file has at most 500 lines. Move a self-contained part into its own type instead of splitting a file in the middle. The only exception is `Spaces/HammerspoonSpaces.swift`, which keeps all private macOS interfaces in one place.
- Keep the bundle identifier `io.github.konermann.desktopcollections`, the hardened runtime and the Apple Events entitlement. Permissions and link handlers depend on them.
- The app cannot use the App Sandbox, because Accessibility and Spaces do not work in it.
- Tests and tools never touch the real settings (`AppPaths.overrideDirectory` sends all files elsewhere), switch real desktops or change link handlers.
- A new file is compiled automatically. A new test also needs a line in `Tests/DesktopCollectionsLogicTests/main.swift`.

## Commands

| Command | What it does |
| --- | --- |
| `sh macos/scripts/run_logic_tests.sh` | Run the unit tests |
| `sh macos/scripts/check_links.sh` | Open real links in test apps, which take the focus for about half a minute |
| `sh macos/scripts/check_quality.sh` | Run the other checks of CI: rules, unit tests, signed build, bundle check |
| `./macos/build.sh` | Build `macos/build/Desktop Collections.app` |
| `sh install.sh --from-source` | Build and install into Applications |
| `sh macos/scripts/package_release.sh` | Pack the build into the ZIP file and the disk image |
| `sh macos/scripts/benchmark_switcher.sh` | Measure the switcher |
| `sh macos/scripts/generate_screenshots.sh` | Draw the pictures in the README and the user guide |

Builds need a [signing certificate](../CONTRIBUTING.md#macos). Without one, `DESKTOP_COLLECTIONS_ALLOW_ADHOC=1` builds an app that loses its permissions with every build. `DESKTOP_COLLECTIONS_BUILD_DIR` moves the build folder.
