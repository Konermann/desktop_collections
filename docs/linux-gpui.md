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

For day-to-day rebuilds from a checkout (compile both C++ and Rust in Toolbx, run unit tests, stage the updated binaries, and automatically restart Desktop Collections):

```sh
./linux/rebuild.sh            # rebuild, test, install, and restart in background
./linux/rebuild.sh --settings # same, and reopen Settings after restarting
```

To stage binaries manually without rebuilding:

```sh
linux/setup.py install-gpui build/gpui-target/release/desktop-collections-gpui \
  build/linux-gpui-platform/desktop-collections
linux/setup.py frontend gpui
```

Open **Desktop Collections** from the Plasma application launcher. `install-gpui` stages the new executables and saves the previous Qt executable if one is installed. If Desktop Collections is already running, `install-gpui` and `install` automatically stop and restart it with the newly installed binary (use `--restart` to force starting/restarting even when stopped, `--settings` to open Settings on restart, or `--no-restart` to stage only). `linux/setup.py restart [--settings]` restarts the installed instance on demand. `frontend gpui` stops the current session instance and selects the Rust frontend for the existing launcher. Startup and link handler changes are available as explicit switches in Settings. Existing shortcut configuration is read from the same settings files and KDE component.

The application launcher and `--settings` open or raise Settings. The configured **Open Settings** shortcut toggles the window while the switcher service stays available. Closing Settings keeps the background service running by default; turn off **Keep Running in Background When Closing Settings** in **General → Maintenance** to make closing the window exit both frontend and companion, or use **Quit** in the Settings navigation bar, `Ctrl+Q`, or **Quit Desktop Collections** in Maintenance to exit completely at any time. **Restart Desktop Collections** in General closes the running frontend and its companion, then starts the same installed build and opens Settings. For an update with GPUI already selected, quit the running instance, stage the frontend and companion from the same checkout, and open the launcher again.

To return to the saved Qt executable, run `linux/setup.py frontend qt` and open the same launcher. Switch to GPUI again with `linux/setup.py frontend gpui`. Uninstall with `linux/setup.py uninstall` to release this application's shortcuts, remove the managed files and restore the link defaults it still owns. `linux/setup.py links-disable` restores all the link defaults, and `linux/setup.py links-disable web` restores only the web defaults.

## Compositor and renderer

| Approach | Workstation result |
| --- | --- |
| KWin TabBox with QML | Integrated focus and fullscreen support. Its TabBox model, keyboard grab and modifier release lifecycle belong to KWin's window switcher. The persistent, collection-aware session and its settings fit a separate shortcut and surface. |
| Qt Quick with a Wayland layer surface | The working Fedora edition. Qt and KDE Frameworks cover layer surfaces, KGlobalAccel, desktop entry launching and the tray. Its visual assets and launcher remain available for rollback. |
| Rust with GPUI and a KDE companion | The chosen layout and Settings implementation. GPUI supplies an accelerated, accessible element tree and independent Wayland surfaces. The existing KDE service retains window identity, collection/search rules, shortcuts, KIO launching, link validation and saved settings. |
| Rust with a replacement compositor client or a KWin script | A Rust reimplementation would need to reverify the tested KWin and KDE service behaviors. A KWin script would move more custom logic into the compositor process. The available Plasma protocols already expose the necessary state and requests. |

The companion runs without loading a QML engine when GPUI owns the interface. It uses nonblocking, bounded JSON messages over private close-on-exec pipes. Search updates carry rows when needed and selection updates carry the current position. Display state, installed app discovery and file writes use the existing KDE service. GPUI loads themed icons through its background asset executor. Theme lookup uses installed desktop icon themes and local image files.

KWin owns the exclusive keyboard focus for the switcher's layer surface. While the switcher overlay is open, the GPUI Wayland backend also inhibits compositor global shortcuts on the overlay surface via `zwp_keyboard_shortcuts_inhibit_manager_v1` and destroys the inhibitor immediately on dismissal—so pressing the Windows (`Meta`) key while tab-switching is caught by the overlay instead of opening Plasma's Application Menu, repeated `Meta+Tab` / `Meta+Shift+Tab` step cleanly without double-advancing, and Plasma's launcher and `Alt+Tab` resume immediately when the switcher closes. The companion keeps the KGlobalAccel component and registers the user's effective binding. `Meta+Tab` is the default switcher shortcut and `Ctrl+Meta+Up` is the default Settings shortcut when no shortcuts have been configured. Desktop Collections never overwrites existing KDE bindings; if KWin already reserves `Meta+Tab` (Walk Through Windows) or `Ctrl+Meta+Up` (Switch One Desktop Up), Settings reports the exact KWin conflict inline so the user can either free the binding in KDE Keyboard Shortcuts or assign another chord. Alt+Tab continues to belong to KWin when reserved. The frontend targets the connector by its GPUI display UUID and starts with KWin's logical output geometry. The device registry supplies the fractional scale labels in Settings. When the switcher dismisses, the frontend destroys the `zwlr_layer_surface_v1` role, unmaps the surface, and acknowledges closure before the companion restores focus or activates the exact window, while retaining the underlying `wl_surface`, viewport, fractional-scale handle, and WGPU swapchain/atlas in a single-slot pool for the next open. Secondary click shields use the existing LayerShellQt adapter.

The pinned GPUI build is Zed revision `ce8287d2db6a529656c58b26161187b499652caf`. Its Linux crates and the local WGPU renderer and Wayland platform backend changes use Apache 2.0. The dependency lockfile records the remaining crate versions. The app code remains MIT. [Third-party notices](../THIRD_PARTY_NOTICES.md) · [Renderer changes](../linux/gpui/vendor/gpui_wgpu/README.md) · [Linux backend changes](../linux/gpui/vendor/gpui_linux/README.md) · [Pinned GPUI source](https://github.com/zed-industries/zed/tree/ce8287d2db6a529656c58b26161187b499652caf/crates/gpui) · [KWin TabBox source](https://github.com/KDE/kwin/tree/master/src/tabbox) · [Plasma Wayland protocols](https://invent.kde.org/libraries/plasma-wayland-protocols/-/tree/master/src/protocols)

## Interface coverage

The comparisons use the project's macOS AppKit and SwiftUI reference captures from `9ae4b18` and synthetic data on Fedora.

| Surface | Linux behavior |
| --- | --- |
| Collection switcher | The active row is centered with quieter neighbors, optional Quick Access and connecting lines, themed icons, keyboard positions, exact desktop/output codes, hover feedback with contextual tooltips, and the selected window context. Red marks remote placement or a cross-collection result. Green marks a local window with a different usual assignment. Blue marks a running Quick Access app. |
| Keyboard and pointer | The KDE shortcut opens or advances the persistent overlay. Tab, Shift+Tab, arrows, wheel and 1–0 navigate. Alt selects Quick Access and Alt+number selects a position in it. Characters filter the active row and Backspace edits the filter. Enter or click activates. Escape restores focus. Pointer hover follows actual motion. |
| Workspace · Collections | Add, remove, double-click inline rename (or `✎` toolbar button), reorder, apply, cycle and restore collections. Native KWin virtual desktop automation (`Refresh Displays`, `Reset Desktop Assignments`, and `Match Virtual Desktops` / equalize) aligns KWin's desktop count and assignments in both shared and independent-output modes. Text inputs support accurate cursor positioning, drag/word/triple-click selection, horizontal scrolling, clipboard/primary selection, word navigation, and undo/redo. |
| Workspace · App Switcher | Running and installed app grids with hover highlights and tooltips, multi-app assignment, Quick Access, Search Only, named collection membership, Window per Collection, All Desktops, hidden apps and an app inspector. The inspector edits the display name, app ID/class match and supported desktop-entry new-window action. |
| Workspace · Activity | Local tracking, total and last activation, accent-colored app usage bars and a seven-day count chart with row hover highlights and tooltips. Existing usage files retain their counts. Dates are populated from new activations. Clear can remove one app's weights or the whole local history. |
| Preferences · General | Per-user startup, KDE settings links, **Automatically Manage Virtual Desktops**, navigation and window policies, Quick Access display mode, both size ranges with live themed previews, **Keep Running in Background When Closing Settings**, restart, explicit **Quit Desktop Collections**, and switcher preference reset. Appearance defaults to System and follows the live Plasma scheme. Light and Dark apply to both surfaces and persist across restart. |
| Preferences · Shortcuts | Record, type, clear, and restore each binding, plus an **Open KDE Shortcuts…** button. Clicking **Type…** auto-focuses and selects an inline editor (accepting `Super`/`Win`/`Control` aliases and normalizing to KDE's canonical `Meta+Ctrl+…` spelling). Recording supports shifted symbols, punctuation, function/navigation keys, and non-ASCII keys. When a requested chord conflicts with KDE or another Desktop Collections action, an inline callout names the conflicting owner/action and offers explicit **Reassign**, **Open KDE Shortcuts…**, or **Dismiss** without silently overwriting KDE bindings. Defaults are `Meta+Tab` for the switcher and `Meta+Ctrl+Up` for Open Settings (which toggles the window). |
| Preferences · Link Routing | Explicit reversible handler installation for web, the three supported editor schemes, and application links. Browser and editor choices follow the active collection. The existing validation policy remains configurable. |
| Advanced · Space Diagnostics | KWin capabilities, activity, active window, exact window IDs, desktop assignments, output geometry and scale. The displayed view supports filters, refresh, copy, and KDE's Virtual Desktops panel. |

KWin virtual desktops can be managed automatically via `org_kde_plasma_virtual_desktop_management` when **Automatically Manage Virtual Desktops** is enabled (default), or manually through the Collections toolbar actions and Plasma's Virtual Desktops panel. GPUI's reset control covers switcher preferences. App-window creation uses specific desktop entry actions when available. Launch and placement use KWin's observed map, desktop and active-window events. Browser-profile support follows installed Linux desktop entries and their declared identities.

## Fedora verification

Acceptance used a disposable native KWin 6.8.4 session on Fedora 45 with two 60 Hz outputs, synthetic app windows, separate XDG paths, and an isolated session bus. The native session was locked and SELinux was enforcing. Virtual‑0 measured 1800 × 1125 logical pixels at 1×. Virtual‑1 measured 1440 × 900 logical pixels at 1.25×. KWin and Qt Quick used OpenGL on the NVIDIA RTX 3070 Ti. GPUI selected the RTX 3070 Ti through Vulkan with NVIDIA driver 620.73.04. A Radeon 610M was also present. The integrated GPUI switcher opened and accepted input on both outputs. Settings reported the verified fractional scale from the Plasma output-device registry.

The tests distinguished two same-title, same-process Wayland windows by UUID and focused the remote one on its actual desktop. Closing a selected window left its sibling untouched. They also focused the XWayland fixture, launched a collection window, landed an across-collection search in Review and focused that exact window on the next search. Window per Collection created and focused a second Notes window on the requested desktop. Ctrl+M moved a native window and Ctrl+P pinned an XWayland window. Escape restored the originating window. Outside clicks on either output and a competing keyboard-exclusive test surface dismissed the switcher. Stationary pointer position preserved keyboard selection. Motion, clicks, and a discrete wheel step through KWin's emulated-input interface selected the expected windows. The workstation's KWin action already owns Alt+Tab and Meta+Tab. Shortcut recording and rollback left those bindings in place.

The Settings checks used real keyboard and pointer input to rename a collection, assign apps, record and reset a hotkey, choose the overlay's output, and change the usage range with its slider. Keyboard paging and discrete wheel input reached the sizing and window-policy controls. Autostart and default routing were enabled and reverted inside the disposable XDG paths. The allowlisted application link and the VS Code and VSCodium fixture variants received their expected URLs. Switching the installed launcher to Qt and back retained the fixture settings and binding. Uninstall released the application shortcuts and removed the staged binaries while preserving saved settings. The GPUI process released its session service with test applications still running.

The installed release opened through the desktop entry in both Breeze Light and Breeze Dark. An existing configuration without an Appearance field followed live Plasma scheme changes in Settings and in the open switcher. Both manual choices applied to both surfaces. A restart from General replaced the frontend and companion processes, reacquired the same D-Bus service and reopened with the saved appearance and shortcut map. The Settings shortcut toggled the window while the switcher remained available. Explicit launch focused the existing Settings window. The release also exercised Qt rollback, autostart, application-link setup and uninstall under the private XDG paths.

With independent KWin desktops enabled, the 1.25× overlay restored the originating XWayland window on Escape and on a click on the other output. The stock KDE Alt+Tab binding still reached the next Wayland window. The same daemon followed an output scale change to 1.7× and back in the virtual session.

The latest release pass also verified all eight feature additions in the disposable KWin 6.8.4 session: hover states and tooltips across Settings tabs, toolbar actions, Activity rows, and switcher tiles; automatic KWin virtual desktop creation/removal on collection add/remove, **Match Virtual Desktops** equalization in both shared (5 → 3) and independent-output (3 → 6 → 3) modes, and toggling auto-management off; full `TextField` editing (caret placement, Home/End, Ctrl+C/X/V/A/Z/Shift+Z/Backspace, Shift+End, mouse drag selection) and double-click inline collection rename (Enter commit, Escape cancel, plus `✎` button); explicit quit via top-bar **Quit**, `Ctrl+Q`, General Maintenance **Quit Desktop Collections**, and closing Settings with **Keep Running in Background When Closing Settings** turned off (confirming both frontend and companion exit and release D-Bus); default `Meta+Tab` and `Ctrl+Meta+Up` bindings with exact inline KWin conflict detection and live activation when those KWin bindings are freed in the disposable session; and accent-colored Activity progress bars in both Dark and Light appearances.

An unlocked physical-output pass and an interactive screen reader pass remain open. The switcher and settings controls expose accessible roles, names, selection and toggle states.

### Performance

The comparison used release binaries for the previous GPUI build (`0c2b645`), the updated GPUI build, and the retained Qt edition (`desktop-collections-qt`). Each ran back-to-back on the same disposable KWin 6.8.4 session, synthetic native Wayland and XWayland windows, and registered shortcut. The workstation's host session reported Fedora 45, NVIDIA OpenGL ES on the RTX 3070 Ti with driver 620.73.04, and SELinux enforcing. The timed tests used the two virtual 60 Hz outputs (`Virtual-0` at 1800 × 1125 / 1× and `Virtual-1` at 1440 × 900 / 1.25×, plus live 1.7× scaling at 1059 × 662). GPUI selected the RTX 3070 Ti through Vulkan (without probing OpenGL/EGL when Vulkan succeeds). Qt Quick used EGL/OpenGL.

| Shortcut / launch to first nonempty buffer | Previous GPUI (`0c2b645`) | Updated GPUI | Retained Qt |
| --- | ---: | ---: | ---: |
| Warm 1×, median / p95, 20 opens | 22.88 / 25.32 ms | **2.73 / 3.51 ms** | 5.46 / 55.68 ms |
| Warm 1.25×, median / p95, 20 opens | 27.33 / 31.29 ms | **3.03 / 8.83 ms** | 5.86 / 6.33 ms |
| Warm 1.7×, median / p95, 20 opens | 26.56 / 27.78 ms | **3.00 / 3.51 ms** | 5.80 / 6.72 ms |
| Warm cross-output alternating (1× ↔ 1.25×), median / p95, 20 opens | 23.56 / 25.55 ms | **2.73 / 2.94 ms** | 5.90 / 6.22 ms |
| First daemon shortcut at 1× / 1.25× / 1.7× | 33.50 / 41.15 / 42.21 ms | **6.88 / 9.98 / 10.17 ms** | 66.76 / 76.03 / 75.53 ms |
| Process-cold `--switcher` at 1× / 1.25×, median of 5 per scale | 307.8 / 320.6 ms | **247.8 / 267.2 ms** | 391.6 / 392.5 ms |
| Warm daemon `--settings`, median / p95 (5 opens) | 78.2 / 171.9 ms | **72.5 / 87.1 ms** | 167.8 ms (first open) |
| Process-cold `--settings`, median of 3 | 315.3 ms | **256.1 ms** | 379.6 ms |

These runs used Wayland protocol logging (`WAYLAND_DEBUG=client`). The start was key delivery through KWin's authorized virtual input or, for a cold launch, the timestamp immediately before process execution. The end was the first buffer-bearing commit of the keyboard-exclusive layer (or `xdg_toplevel` for Settings). Daemon tests waited for KWin, catalog discovery, and GPU warmup. GPUI's internal `first_frame_us` markers across all 20 warm opens per mode showed **1.72 / 2.00 ms** at 1×, **1.81 / 2.20 ms** at 1.25×, **1.82 / 2.13 ms** at 1.7×, and **1.72 / 1.88 ms** cross-output (vs 13.57–16.02 ms median previously and 5.01–5.53 ms in Qt).

KWin's installed **Scale** effect was active during the entrance of the original layer type. The switcher and its click shields request KWin's `utility` layer scope so the overlay appears immediately at full opacity while ordinary Settings windows still animate normally. [KWin layer types](https://raw.githubusercontent.com/KDE/kwin/Plasma/6.8/src/layershellv1window.cpp) · [KWin Scale effect](https://raw.githubusercontent.com/KDE/kwin/Plasma/6.8/src/plugins/scale/package/contents/code/main.js)

| Optimization progression (warm shortcut → first buffer, median) | 1× | 1.25× |
| --- | ---: | ---: |
| `3b63eb6` baseline GPUI | 42.9 ms | 95.7 ms |
| Utility scope + shared GPU pipelines + deferred swapchain (`0c2b645`, re-measured) | 22.9 ms | 27.3 ms |
| + Pooled layer-shell surface/renderer, immediate commit flush, immediate pipe push, Vulkan-first init & font warmup | **2.73 ms** | **3.03 ms** |

Pooling the `wl_surface`, `wp_viewport`, `wp_fractional_scale_v1`, and `WgpuRenderer` (while still destroying `zwlr_layer_surface_v1` and attaching a null buffer on dismiss) eliminated repeated `vkCreateWaylandSurfaceKHR`, `get_capabilities` registry/dmabuf roundtrips, `vkCreateSwapchainKHR`, and glyph/icon atlas uploads. Warm phase medians at 1.25× dropped from 0.99 / 6.67 / 6.63 / 13.40 ms (`key→role`, `role→commit`, `commit→configure`, `configure→buffer`) to **0.97 / 0.05 / 1.14 / 0.84 ms**. Pre-sizing the warmup swapchain to the active display's physical pixels and pre-resolving UI font faces during daemon idle reduced even the first daemon shortcut from 33.5–41.2 ms down to **6.88–9.98 ms**. Probing Vulkan before falling back to OpenGL cut cold `--switcher` startup by 17–20% and avoided loading EGL/GL libraries into resident memory. Thin LTO and symbol stripping reduced the GPUI release binary from **41 MiB to 28 MiB** (-31.7%).

| Interaction, activation & binary size | Previous GPUI (`0c2b645`) | Updated GPUI | Retained Qt |
| --- | ---: | ---: | ---: |
| 60 Hz arrow burst highlight, median / p95 (60 keys) | 9.48 / 12.53 ms | **0.77 / 2.50 ms** | 12.37 / 14.72 ms |
| 60 Hz arrow burst frame gap, median / p95 | 16.66 / 17.03 ms | **16.73 / 17.05 ms** | 16.71 / 17.02 ms |
| Typed search highlight, median / p95 (20 keys) | 1.24 / 2.43 ms | **1.22 / 1.56 ms** | 1.06 / 10.58 ms |
| Exact local XWayland focus, median / p95 (6 runs) | 4.08 / 5.37 ms | **1.55 / 1.90 ms** | 2.88 / 3.09 ms |
| Exact remote Wayland focus, median / p95 (6 runs) | 4.70 / 4.93 ms | **1.95 / 2.20 ms** | 14.97 / 15.44 ms |
| Release binary size (frontend + companion) | 41 + 1.4 MiB | **28 + 1.4 MiB** | 1.2 MiB |

| Memory lifecycle (combined PSS / Private_Dirty from `smaps_rollup`) | Previous GPUI (`0c2b645`) | Updated GPUI | Retained Qt |
| --- | ---: | ---: | ---: |
| Fresh idle daemon (post-warmup) | 90.1 / 55.0 MiB | **80.4 / 43.8 MiB** | 69.5 / 60.7 MiB |
| Switcher open (20th open) | 103.0 / 59.2 MiB | **89.2 / 47.3 MiB** | 105.5 / 92.0 MiB |
| Idle after 20 switcher opens | 99.0 / 59.2 MiB | **85.2 / 47.3 MiB** | 101.5 / 92.1 MiB |
| Settings open (after browsing tabs) | 110.9 / 66.3 MiB | **103.6 / 53.6 MiB** | 106.9 / 97.2 MiB |
| Idle after closing Settings (`malloc_trim(0)`) | 110.9 / 66.3 MiB | **101.2 / 51.1 MiB** | 106.9 / 97.2 MiB |
| Idle CPU ticks over 15 s (post-Settings, 100 Hz) | 0 | 1 | 0 |

Memory figures sum the GPUI frontend and companion processes together (or the single Qt process). Trimming initial per-surface GPU instance buffers from 2 MiB to 256 KiB, avoiding eager OpenGL/EGL loading, and calling `malloc_trim(0)` after Settings closes lowered combined Private_Dirty memory by **11.2–15.2 MiB** versus the previous GPUI build and by **44–46 MiB** versus the retained Qt build across steady-state usage. The virtual session leaves physical scanout latency unmeasured.

### Preview captures

- [Collection overlay](linux-gpui-previews/overlay-collection.png) · [Quick Access over a test window](linux-gpui-previews/overlay-quick.png) · [Cross-collection search](linux-gpui-previews/overlay-search.png) · [Light appearance](linux-gpui-previews/overlay-light.png) · [1.25× output](linux-gpui-previews/overlay-fractional.png)
- [Collections](linux-gpui-previews/settings-collections.png) · [App Switcher](linux-gpui-previews/settings-apps.png) · [Window assignment grids](linux-gpui-previews/settings-app-grids.png) · [Activity](linux-gpui-previews/settings-activity.png)
- [General](linux-gpui-previews/settings-general.png) · [Live icon sizing](linux-gpui-previews/settings-sizing.png) · [Shortcuts](linux-gpui-previews/settings-shortcuts.png) · [Link Routing](linux-gpui-previews/settings-links.png) · [Space Diagnostics](linux-gpui-previews/settings-diagnostics.png)
