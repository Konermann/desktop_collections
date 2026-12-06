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

The application launcher and `--settings` open or raise Settings. The configured **Open Settings** shortcut toggles the window while the switcher service stays available. **Restart Desktop Collections** in General closes the running frontend and its companion, then starts the same installed build and opens Settings. For an update with GPUI already selected, quit the running instance, stage the frontend and companion from the same checkout, and open the launcher again.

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

The pinned GPUI build is Zed revision `ce8287d2db6a529656c58b26161187b499652caf`. Its Linux crates and the local WGPU renderer change use Apache 2.0. The dependency lockfile records the remaining crate versions. The app code remains MIT. [Third-party notices](../THIRD_PARTY_NOTICES.md) · [Renderer changes](../linux/gpui/vendor/gpui_wgpu/README.md) · [Pinned GPUI source](https://github.com/zed-industries/zed/tree/ce8287d2db6a529656c58b26161187b499652caf/crates/gpui) · [KWin TabBox source](https://github.com/KDE/kwin/tree/master/src/tabbox) · [Plasma Wayland protocols](https://invent.kde.org/libraries/plasma-wayland-protocols/-/tree/master/src/protocols)

## Interface coverage

The comparisons use the project's macOS AppKit and SwiftUI reference captures from `9ae4b18` and synthetic data on Fedora.

| Surface | Linux behavior |
| --- | --- |
| Collection switcher | The active row is centered with quieter neighbors, optional Quick Access and connecting lines, themed icons, keyboard positions, exact desktop/output codes and the selected window context. Red marks remote placement or a cross-collection result. Green marks a local window with a different usual assignment. Blue marks a running Quick Access app. |
| Keyboard and pointer | The KDE shortcut opens or advances the persistent overlay. Tab, Shift+Tab, arrows, wheel and 1–0 navigate. Alt selects Quick Access and Alt+number selects a position in it. Characters filter the active row and Backspace edits the filter. Enter or click activates. Escape restores focus. Pointer hover follows actual motion. |
| Workspace · Collections | Add, remove, rename, reorder, apply, cycle and restore collections. Independent KWin desktops get per-output assignments. Shared mode shows a single desktop assignment and offers a separate switcher output. |
| Workspace · App Switcher | Running and installed app grids, multi-app assignment, Quick Access, Search Only, named collection membership, Window per Collection, All Desktops, hidden apps and an app inspector. The inspector edits the display name, app ID/class match and supported desktop-entry new-window action. |
| Workspace · Activity | Local tracking, total and last activation, app usage weights and a seven-day count chart. Existing usage files retain their counts. Dates are populated from new activations. Clear can remove one app's weights or the whole local history. |
| Preferences · General | Per-user startup, KDE settings links, navigation and window policies, Quick Access display mode, both size ranges with live themed previews, restart, and switcher preference reset. Appearance defaults to System and follows the live Plasma scheme. Light and Dark apply to both surfaces and persist across restart. |
| Preferences · Shortcuts | Record, type, clear, and restore each binding. The companion checks KDE reservations and reports collisions. Each of the ten direct collection bindings is editable. The Open Settings shortcut toggles the window. |
| Preferences · Link Routing | Explicit reversible handler installation for web, the three supported editor schemes, and application links. Browser and editor choices follow the active collection. The existing validation policy remains configurable. |
| Advanced · Space Diagnostics | KWin capabilities, activity, active window, exact window IDs, desktop assignments, output geometry and scale. The displayed view supports filters, refresh, copy, and KDE's Virtual Desktops panel. |

KWin manages its desktop count through the native Virtual Desktops panel. GPUI's reset control covers switcher preferences. App-window creation uses specific desktop entry actions when available. Launch and placement use KWin's observed map, desktop and active-window events. Browser-profile support follows installed Linux desktop entries and their declared identities.

## Fedora verification

Acceptance used a disposable native KWin 6.8.4 session on Fedora 45 with two 60 Hz outputs, synthetic app windows, separate XDG paths, and an isolated session bus. The native session was locked and SELinux was enforcing. Virtual‑0 measured 1800 × 1125 logical pixels at 1×. Virtual‑1 measured 1440 × 900 logical pixels at 1.25×. KWin and Qt Quick used OpenGL on the NVIDIA RTX 3070 Ti. GPUI selected the RTX 3070 Ti through Vulkan with NVIDIA driver 620.73.04. A Radeon 610M was also present. The integrated GPUI switcher opened and accepted input on both outputs. Settings reported the verified fractional scale from the Plasma output-device registry.

The tests distinguished two same-title, same-process Wayland windows by UUID and focused the remote one on its actual desktop. Closing a selected window left its sibling untouched. They also focused the XWayland fixture, launched a collection window, landed an across-collection search in Review and focused that exact window on the next search. Window per Collection created and focused a second Notes window on the requested desktop. Ctrl+M moved a native window and Ctrl+P pinned an XWayland window. Escape restored the originating window. Outside clicks on either output and a competing keyboard-exclusive test surface dismissed the switcher. Stationary pointer position preserved keyboard selection. Motion, clicks, and a discrete wheel step through KWin's emulated-input interface selected the expected windows. The workstation's KWin action already owns Alt+Tab and Meta+Tab. Shortcut recording and rollback left those bindings in place.

The Settings checks used real keyboard and pointer input to rename a collection, assign apps, record and reset a hotkey, choose the overlay's output, and change the usage range with its slider. Keyboard paging and discrete wheel input reached the sizing and window-policy controls. Autostart and default routing were enabled and reverted inside the disposable XDG paths. The allowlisted application link and the VS Code and VSCodium fixture variants received their expected URLs. Switching the installed launcher to Qt and back retained the fixture settings and binding. Uninstall released the application shortcuts and removed the staged binaries while preserving saved settings. The GPUI process released its session service with test applications still running.

The installed release opened through the desktop entry in both Breeze Light and Breeze Dark. An existing configuration without an Appearance field followed live Plasma scheme changes in Settings and in the open switcher. Both manual choices applied to both surfaces. A restart from General replaced the frontend and companion processes, reacquired the same D-Bus service and reopened with the saved appearance and shortcut map. The Settings shortcut toggled the window while the switcher remained available. Explicit launch focused the existing Settings window. The release also exercised Qt rollback, autostart, application-link setup and uninstall under the private XDG paths.

With independent KWin desktops enabled, the 1.25× overlay restored the originating XWayland window on Escape and on a click on the other output. The stock KDE Alt+Tab binding still reached the next Wayland window. The same daemon followed an output scale change to 1.7× and back in the virtual session.

An unlocked physical-output pass and an interactive screen reader pass remain open. The switcher and settings controls expose accessible roles, names, selection and toggle states.

### Performance

The comparison used release binaries for GPUI `3b63eb69cb66e0f6f8f88d65a79c2586c15e0422`, the updated GPUI build, and the retained Qt edition. Each ran on the same KWin 6.8.4 session, synthetic native Wayland and XWayland windows, and registered shortcut. The workstation's live Wayland session reported NVIDIA OpenGL ES on the RTX 3070 Ti with driver 620.73.04, a DP-3 output at 1.7×, and SELinux enforcing. The timed test used the two virtual 60 Hz outputs described above. GPUI selected the same GPU through Vulkan. Qt Quick used EGL/OpenGL.

| First nonempty buffer | 3b63eb6 GPUI | Updated GPUI | Retained Qt |
| --- | ---: | ---: | ---: |
| Warm 1×, median / p95, 20 opens | 42.9 / 45.1 ms | **31.1 / 33.4 ms** | 5.9 / 6.1 ms |
| Warm 1.25×, median / p95, 20 opens | 95.7 / 100.7 ms | **35.7 / 38.7 ms** | 6.3 / 6.5 ms |
| First daemon shortcut at 1× / 1.25×, one run per scale | 50.4 / 66.6 ms | 39.9 / 42.1 ms | 69.1 / 77.4 ms |
| Process-cold `--switcher` at 1× / 1.25×, median of three per scale | 289.6 / 328.2 ms | 290.9 / 314.9 ms | 380.0 / 407.3 ms |

These runs used Wayland protocol logging. The start was key delivery through KWin's authorized virtual input or, for a cold launch, the time immediately before process execution. The end was the first buffer-bearing commit of the keyboard-exclusive layer. Daemon tests waited for KWin and catalog discovery and GPU initialization. The process-cold runs reused the workstation's existing filesystem and driver caches. GPUI's built-in first-frame marker precedes surface submission. Qt records its marker on `frameSwapped`. The protocol boundary gives all three builds the same comparison point.

KWin's installed **Scale** effect was active during the entrance of the original layer type. With a pipeline-cache prototype at 1×, the panel began to appear after 23–35 ms and reached its final captured color after 218–228 ms across four opens. Unloading the candidate effects in the private session made the same build reach full opacity at its first sampled frame, after 26–41 ms. With the effects loaded, the switcher and its click shields now request KWin's utility surface type. Four sampled openings with that type reached full opacity after 31–40 ms in the scope-only build. The normal Settings window still triggered Scale in the same run. [KWin layer types](https://raw.githubusercontent.com/KDE/kwin/Plasma/6.8/src/layershellv1window.cpp) · [KWin Scale effect](https://raw.githubusercontent.com/KDE/kwin/Plasma/6.8/src/plugins/scale/package/contents/code/main.js)

| Warm shortcut to first buffer, median | 1× | 1.25× |
| --- | ---: | ---: |
| Baseline | 42.9 ms | 95.7 ms |
| Utility type | 42.8 ms | 94.0 ms |
| Utility type and shared GPU pipelines | 32.5 ms | 83.0 ms |
| Also defer swapchain configuration until the first draw | 31.1 ms | 35.7 ms |

Each intermediate build used 20 warm opens per scale. Client preparation reached the layer request in about 1.5 ms in both GPUI editions. Pipeline creation was repeated on each open in the baseline. The new renderer shares those immutable objects on the existing device. On the fractional output, KWin delivered initial scale changes before the first layer configure. Deferring the swapchain let GPUI use the settled logical size and scale for the first draw. At 1.25×, the final warm medians for layer request to empty commit, empty commit to configure, and configure to first buffer were 6.5, 7.2 and 20.7 ms. The daemon prepares the GPU device and bounded icon assets ahead of the shortcut. Each dismissal releases the keyboard role, Wayland surface, and swapchain.

| Input-to-buffer measurement, 1× / 1.25× | 3b63eb6 GPUI | Updated GPUI | Retained Qt |
| --- | ---: | ---: | ---: |
| Isolated arrow to next buffer, median of 32 arrows per scale | 1.66 / 1.60 ms | 1.68 / 1.63 ms | 1.87 / 1.91 ms |
| Isolated arrow to next buffer, p95 | 1.77 / 1.71 ms | 1.81 / 1.73 ms | 1.93 / 2.18 ms |
| 60 Hz arrow burst, buffer interval median | 16.89 / 16.91 ms | 16.87 / 16.89 ms | 16.68 / 16.63 ms |
| 60 Hz arrow burst, buffer interval p95 | 17.45 / 17.83 ms | 17.68 / 17.60 ms | 17.70 / 17.83 ms |

The arrow measurements used the next buffer-bearing commit of the open overlay. Each window produced 59–60 measured gaps during the 60-key burst. Four additional captures per scale sampled KWin's composed image alongside buffer traces. The first changed sample showed the panel's final color in each run, with upper bounds of 28–46 ms at 1× and 29–47 ms at 1.25× from the shortcut. Polling KWin for a screenshot can influence render scheduling. The virtual session leaves physical scanout latency unmeasured.

| Activation and idle, 1× / 1.25× | 3b63eb6 GPUI | Updated GPUI | Retained Qt |
| --- | ---: | ---: | ---: |
| Exact local XWayland focus, median | 9.0 / 9.2 ms | 8.5 / 8.6 ms | 3.1 / 3.1 ms |
| Exact remote Wayland focus, median | 9.2 / 9.0 ms | 9.3 / 9.5 ms | 14.3 / 15.6 ms |
| Idle CPU ticks over 15 seconds | 2 / 0 | 0 / 0 | 0 / 0 |
| Idle proportional resident memory | 101.7 / 101.4 MiB | 98.4 / 98.8 MiB | 104.6 / 106.3 MiB |

Activation measures six selections at each scale from the controller accepting the selection to KWin confirming focus on the exact requested window. The remote native target also required a desktop change. Idle figures include the GPUI frontend and companion together or the single Qt process.

### Preview captures

- [Collection overlay](linux-gpui-previews/overlay-collection.png) · [Quick Access over a test window](linux-gpui-previews/overlay-quick.png) · [Cross-collection search](linux-gpui-previews/overlay-search.png) · [Light appearance](linux-gpui-previews/overlay-light.png) · [1.25× output](linux-gpui-previews/overlay-fractional.png)
- [Collections](linux-gpui-previews/settings-collections.png) · [App Switcher](linux-gpui-previews/settings-apps.png) · [Window assignment grids](linux-gpui-previews/settings-app-grids.png) · [Activity](linux-gpui-previews/settings-activity.png)
- [General](linux-gpui-previews/settings-general.png) · [Live icon sizing](linux-gpui-previews/settings-sizing.png) · [Shortcuts](linux-gpui-previews/settings-shortcuts.png) · [Link Routing](linux-gpui-previews/settings-links.png) · [Space Diagnostics](linux-gpui-previews/settings-diagnostics.png)
