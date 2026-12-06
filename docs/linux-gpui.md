# Desktop Collections on KDE with GPUI

The Rust frontend renders the switcher and all seven Settings pages. It reads the same collections, assignments, shortcuts, link routes, and usage data as the Qt edition. The per-user installer can keep both interfaces ready to run.

## Build and run

Run from the repository root. The CMake build includes the KDE companion and the standalone Qt interface.

```sh
toolbox run --container desktop-collections-dev cmake -S linux -B build/linux-gpui-platform -G Ninja -DCMAKE_BUILD_TYPE=Release
toolbox run --container desktop-collections-dev cmake --build build/linux-gpui-platform
toolbox run --container desktop-collections-dev ctest --test-dir build/linux-gpui-platform --output-on-failure
toolbox run --container desktop-collections-dev env CARGO_TARGET_DIR="$PWD/build/gpui-target" cargo build --manifest-path linux/gpui/Cargo.toml --release --locked
toolbox run --container desktop-collections-dev env CARGO_TARGET_DIR="$PWD/build/gpui-target" cargo test --manifest-path linux/gpui/Cargo.toml --release --locked
```

The [Qt build guide](linux.md#build-and-run) lists the companion's prerequisites. The GPUI build also uses Cargo, Rust, `fontconfig-devel`, `wayland-devel`, and the Wayland and Vulkan libraries on the host. The Fedora 45 Toolbx built with Rust 1.100.0 and Plasma Wayland Protocols 1.23. The checkout needs access to the Cargo registries and the pinned GPUI Git revision on its first build.

Run on the host Plasma Wayland session. The first command opens Settings. Use `--switcher` for the overlay or `--daemon` for the tray and any previously enabled hotkeys. An existing Desktop Collections session receives subsequent commands through the same session service.

```sh
build/gpui-target/release/desktop-collections-gpui \
  --platform "$PWD/build/linux-gpui-platform/desktop-collections" \
  --setup "$PWD/linux/setup.py" --settings
```

Use the installed launcher to run one interface at a time. If an existing instance is already running, close it from its tray menu before trying the other build.

## Per-user install and rollback

```sh
linux/setup.py install-gpui build/gpui-target/release/desktop-collections-gpui \
  build/linux-gpui-platform/desktop-collections
linux/setup.py frontend gpui
```

Open **Desktop Collections** from the Plasma application launcher. `install-gpui` stages the new executables and saves the previous Qt executable if one is installed. `frontend gpui` stops the current session instance and selects the Rust frontend for the existing launcher. Startup and link handler changes are available as explicit switches in Settings. Existing shortcut configuration is read from the same settings files and KDE component.

To return to the saved Qt executable, run `linux/setup.py frontend qt` and open the same launcher. Switch to GPUI again with `linux/setup.py frontend gpui`. Uninstall with `linux/setup.py uninstall` to release this application's shortcuts, remove the managed files and restore the link defaults it still owns. `linux/setup.py links-disable` restores all the link defaults, and `linux/setup.py links-disable web` restores only the web defaults.

## Compositor and renderer

| Approach | Workstation result |
| --- | --- |
| KWin TabBox with QML | Integrated focus and fullscreen support. Its TabBox model, keyboard grab and modifier release lifecycle belong to KWin's window switcher. The persistent, collection-aware session and its settings fit a separate shortcut and surface. |
| Qt Quick with a Wayland layer surface | The working Fedora edition. Qt and KDE Frameworks cover layer surfaces, KGlobalAccel, desktop entry launching and the tray. Its visual assets and launcher remain available for rollback. |
| Rust with GPUI and a KDE companion | The chosen layout and Settings implementation. GPUI supplies an accelerated, accessible element tree and independent Wayland surfaces. The existing KDE service retains window identity, collection/search rules, shortcuts, KIO launching, link validation and saved settings. |
| Rust with a replacement compositor client or a KWin script | A Rust reimplementation would need to reverify the tested KWin and KDE service behaviors. A KWin script would move more custom logic into the compositor process. The available Plasma protocols already expose the necessary state and requests. |

The companion runs without loading a QML engine when GPUI owns the interface. It uses nonblocking, bounded JSON messages over private close-on-exec pipes. Search updates carry rows when needed and selection updates carry the current position. Display state, installed app discovery and file writes use the existing KDE service. GPUI loads themed icons through its background asset executor. Theme lookup uses installed desktop icon themes and local image files.

KWin owns the exclusive keyboard focus for the switcher's layer surface. The companion keeps the KGlobalAccel component and registers the user's effective binding. Ctrl+Meta+Tab is the default when no switcher shortcut has been configured. Alt+Tab continues to belong to KWin when reserved. The frontend targets the connector by its GPUI display UUID and starts with KWin's logical output geometry. The device registry supplies the fractional scale labels in Settings. When the switcher dismisses, the frontend acknowledges the surface closure before the companion restores focus or activates the exact window. Secondary click shields use the existing LayerShellQt adapter.

The pinned GPUI build is Zed revision `ce8287d2db6a529656c58b26161187b499652caf`. Its resolved Zed workspace crates for Linux declare Apache 2.0. The dependency lockfile records the remaining crate versions. The app code remains MIT. [Third-party notices](../THIRD_PARTY_NOTICES.md) · [Pinned GPUI source](https://github.com/zed-industries/zed/tree/ce8287d2db6a529656c58b26161187b499652caf/crates/gpui) · [KWin TabBox source](https://github.com/KDE/kwin/tree/master/src/tabbox) · [Plasma Wayland protocols](https://invent.kde.org/libraries/plasma-wayland-protocols/-/tree/master/src/protocols)

## Interface coverage

The comparisons use the project's macOS AppKit and SwiftUI reference captures from `9ae4b18` and synthetic data on Fedora.

| Surface | Linux behavior |
| --- | --- |
| Collection switcher | The active row is centered with quieter neighbors, optional Quick Access and connecting lines, themed icons, keyboard positions, exact desktop/output codes and the selected window context. Red marks remote placement or a cross-collection result. Green marks a local window with a different usual assignment. Blue marks a running Quick Access app. |
| Keyboard and pointer | The KDE shortcut opens or advances the persistent overlay. Tab, Shift+Tab, arrows, wheel and 1–0 navigate. Alt selects Quick Access and Alt+number selects a position in it. Characters filter the active row and Backspace edits the filter. Enter or click activates. Escape restores focus. Pointer hover follows actual motion. |
| Workspace · Collections | Add, remove, rename, reorder, apply, cycle and restore collections. Independent KWin desktops get per-output assignments. Shared mode shows a single desktop assignment and offers a separate switcher output. |
| Workspace · App Switcher | Running and installed app grids, multi-app assignment, Quick Access, Search Only, named collection membership, Window per Collection, All Desktops, hidden apps and an app inspector. The inspector edits the display name, app ID/class match and supported desktop-entry new-window action. |
| Workspace · Activity | Local tracking, total and last activation, app usage weights and a seven-day count chart. Existing usage files retain their counts. Dates are populated from new activations. Clear can remove one app's weights or the whole local history. |
| Preferences · General | Per-user startup, KDE settings links, navigation and window policies, Quick Access display mode, both size ranges with live themed previews, and switcher preference reset. |
| Preferences · Shortcuts | Record, type, clear, and restore each binding. The companion checks KDE reservations and reports collisions. Each of the ten direct collection bindings is editable. |
| Preferences · Link Routing | Explicit reversible handler installation for web, the three supported editor schemes, and application links. Browser and editor choices follow the active collection. The existing validation policy remains configurable. |
| Advanced · Space Diagnostics | KWin capabilities, activity, active window, exact window IDs, desktop assignments, output geometry and scale. The displayed view supports filters, refresh, copy, and KDE's Virtual Desktops panel. |

KWin manages its desktop count through the native Virtual Desktops panel. Mission Control controls, private macOS Spaces commands and the macOS factory-reset and restart commands have no GPUI counterpart. App-window creation uses specific desktop entry actions when available. GPUI does not expose a launch token for the companion's KIO job, so launch and placement use KWin's observed map, desktop and active-window events. Browser-profile support follows installed Linux desktop entries and their declared identities.

## Fedora verification

Acceptance used a disposable native KWin 6.8.4 session on Fedora 45 with two 60 Hz outputs, synthetic app windows, separate XDG paths, and an isolated session bus. The native session was locked and SELinux was enforcing. Virtual‑0 measured 1800 × 1125 logical pixels at 1×. Virtual‑1 measured 1440 × 900 logical pixels at 1.25×. KWin and Qt Quick used OpenGL on the NVIDIA RTX 3070 Ti. GPUI selected the RTX 3070 Ti through Vulkan with NVIDIA driver 620.73.04. A Radeon 610M was also present. The integrated GPUI switcher opened and accepted input on both outputs. Settings reported the verified fractional scale from the Plasma output-device registry.

The tests distinguished two same-title, same-process Wayland windows by UUID and focused the remote one on its actual desktop. Closing a selected window left its sibling untouched. They also focused the XWayland fixture, launched a collection window, landed an across-collection search in Review and focused that exact window on the next search. Window per Collection created and focused a second Notes window on the requested desktop. Ctrl+M moved a native window and Ctrl+P pinned an XWayland window. Escape restored the originating window. Outside clicks on either output and a competing keyboard-exclusive test surface dismissed the switcher. Stationary pointer position preserved keyboard selection. Motion, clicks, and a discrete wheel step through KWin's emulated-input interface selected the expected windows. The workstation's KWin action already owns Alt+Tab and Meta+Tab. Shortcut recording and rollback left those bindings in place.

The Settings checks used real keyboard and pointer input to rename a collection, assign apps, record and reset a hotkey, choose the overlay's output, and change the usage range with its slider. Keyboard paging and discrete wheel input reached the sizing and window-policy controls. Autostart and default routing were enabled and reverted inside the disposable XDG paths. The allowlisted application link and the VS Code and VSCodium fixture variants received their expected URLs. Switching the installed launcher to Qt and back retained the fixture settings and binding. Uninstall released the application shortcuts and removed the staged binaries while preserving saved settings. The GPUI process released its session service with test applications still running.

An unlocked physical-output pass and an interactive screen reader pass remain open. The switcher and settings controls expose accessible roles, names, selection and toggle states.

### Performance

The installed frontends used the same fixture windows, actual shortcut, Plasma session and output at 1×. The trace runs matched the compositor-authorized shortcut event to the first non-empty Wayland buffer commit for the exclusive layer surface. Quiet runs measured the frontend markers, arrow-key bursts and active-window events separately.

| Measure | GPUI | Saved Qt build |
| --- | ---: | ---: |
| Cold direct open, frontend marker | 266 ms | 71 ms |
| First daemon shortcut, first buffer commit with tracing | 48.4 ms | 68.8 ms |
| Warm shortcut to first buffer commit, 11 opens with tracing | 33.4 ms median | 5.4 ms median |
| Warm first-frame marker, 11 quiet opens | 26.9 ms median | 5.0 ms median |
| Arrow key to highlight submission, 60 events | 1.7 ms median / 9.7 ms p95 | 12.2 ms median / 15.4 ms p95 |
| Frame intervals during the same 60 Hz burst | 16.7 ms median / 17.5 ms p95 | 16.6 ms median / 17.6 ms p95 |
| Existing exact XWayland focus from selection | 13.8 ms | 2.6 ms |
| Existing exact remote Wayland focus from selection | 13.0 ms | 9.9 ms |
| Idle after closing, 15 seconds | 0 CPU ticks, 115 MiB PSS | 0 CPU ticks, 103 MiB PSS |

The GPUI first-frame marker runs at a native frame callback before submission. The Qt marker runs on `frameSwapped`. The quiet highlight marker runs after the submitting window update in GPUI and on `frameSwapped` in Qt. These timings describe client submission and compositor focus acknowledgments. Physical scanout was outside the measurement.

The GPUI daemon prepares its Vulkan device and the current collection's icon assets after KWin and the catalog are ready. The background layer role used for setup was destroyed without attaching a buffer. For warm opens, traces put a median of 22.3 ms between the GPUI layer request and its initial bufferless commit. The pinned backend creates a WGPU surface, atlas, and render pipelines in that interval. A centered 1120 × 560 prototype had a 34.4 ms warm median at the same Wayland boundary and offered no speed advantage over the full-output surface in that comparison. Dismissing the shipped layer releases its keyboard role and avoids keeping a mapped overlay during idle.

### Preview captures

- [Collection overlay](linux-gpui-previews/overlay-collection.png) · [Quick Access over a test window](linux-gpui-previews/overlay-quick.png) · [Cross-collection search](linux-gpui-previews/overlay-search.png) · [Light appearance](linux-gpui-previews/overlay-light.png) · [1.25× output](linux-gpui-previews/overlay-fractional.png)
- [Collections](linux-gpui-previews/settings-collections.png) · [App Switcher](linux-gpui-previews/settings-apps.png) · [Window assignment grids](linux-gpui-previews/settings-app-grids.png) · [Activity](linux-gpui-previews/settings-activity.png)
- [General](linux-gpui-previews/settings-general.png) · [Live icon sizing](linux-gpui-previews/settings-sizing.png) · [Shortcuts](linux-gpui-previews/settings-shortcuts.png) · [Link Routing](linux-gpui-previews/settings-links.png) · [Space Diagnostics](linux-gpui-previews/settings-diagnostics.png)
