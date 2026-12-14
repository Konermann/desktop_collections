# Desktop Collections for Linux (KDE Plasma Wayland)

Desktop Collections for Linux is a single-binary, 100% pure-Rust application built on standalone **GPUI `0.3.0`** with native Wayland/KWin protocols and D-Bus integration. It requires no Qt, QML, C++, KDE Frameworks (KF6), or CMake runtime or build dependencies, and preserves full feature parity and on-disk configuration compatibility (`~/.config/desktop-collections/settings.json`, `usage.json`, `links-state.json`).

## Architecture

- **Single-process Rust binary (`desktop-collections`)**:
  - **UI (`linux/src/main.rs`, `overlay.rs`, `platform.rs`, `style.rs`, `settings/`)**: Renders the low-latency LayerShell switcher overlay and seven-page Settings interface on standalone GPUI `0.3.0` (Vulkan-first WGPU backend, pooled Wayland layer surface, cached themed icon resolution). Communicates with the in-process controller via strongly typed Rust channels (`UiCommand` / `Event`) with zero JSON IPC overhead.
  - **KWin & Wayland client (`linux/src/backend/kwin.rs`, `plasma_protocols.rs`, `linux/protocols/`)**: Binds `org_kde_plasma_window_management` (v17..=21), `org_kde_plasma_virtual_desktop_management` (v2..=4), `kde_output_device_registry_v2` (fractional output scales), `zxdg_output_manager_v1`, `kde_output_order_v1`, `kde_primary_output_v1`, and zero-GPU `wl_shm` + `wp_viewport` + `zwlr_layer_shell_v1` secondary-monitor click shields; watches `kwinrc` (`PerOutputVirtualDesktops`) via `inotify`; monitors `org.kde.ActivityManager` and fail-closed `org.freedesktop.ScreenSaver` over D-Bus (`zbus 6`).
  - **Global shortcuts (`linux/src/backend/shortcuts.rs`)**: Direct `zbus 6` client for `org.kde.kglobalaccel` supporting non-stealing shortcut registration, conflict detection, explicit opt-in reassignment, `setInactive` on shutdown, and live `globalShortcutPressed` / `yourShortcutsChanged` signals. While the switcher overlay is open, the GPUI Wayland backend inhibits compositor global shortcuts via `zwp_keyboard_shortcuts_inhibit_manager_v1` so bare `Meta` does not trigger Plasma's Application Launcher during tab-switching.
  - **Session service & tray (`linux/src/backend/dbus_service.rs`)**: Claims the single-instance session D-Bus name `io.github.Konermann.DesktopCollections` (`/DesktopCollections`), exposes the Plasma system tray (`org.kde.StatusNotifierItem` + `com.canonical.dbusmenu`, re-registering across `plasmashell` restarts), sends failure notifications (`org.freedesktop.Notifications`), and monitors live Plasma appearance and icon theme changes (`org.freedesktop.portal.Settings` + `kdeglobals` `inotify`).
  - **Desktop entries & launching (`linux/src/backend/desktop_entries.rs`)**: Pure-Rust XDG `.desktop` scanner across `XDG_DATA_HOME`, `XDG_DATA_DIRS`, Flatpak, and Snap directories with `inotify` refresh, `Exec=` field-code expansion, New Window action selection, and detached (`setsid`) launch with `XDG_ACTIVATION_TOKEN` / `DESKTOP_STARTUP_ID`.
  - **Core model, persistence & link routing (`linux/src/backend/model.rs`, `preferences.rs`, `links.rs`)**: Exact window/app identity resolution, collection and Quick Access rows, NFD diacritic-folded ranked search, atomic `0600` XDG file persistence preserving corrupted user configs, salted/bounded local usage statistics, and sanitized web/editor/application link routing.
  - **Vendored Apache-2.0 GPUI `0.3.0` crates (`linux/vendor/`)**: Minimal targeted modifications to crates.io `gpui_renderer_wgpu` `0.3.0` and `gpui_platform_linux` `0.3.0`. [Third-party notices](../../THIRD_PARTY_NOTICES.md) · [Renderer changes](../vendor/gpui_renderer_wgpu/README.md) · [Linux backend changes](../vendor/gpui_platform_linux/README.md)

## Build and run

Run from the repository root inside the rootless Fedora 45 Toolbx (`desktop-collections-dev`) or directly on a Fedora host with Rust/Cargo installed:

```sh
toolbox run --container desktop-collections-dev env CARGO_TARGET_DIR="$PWD/build/gpui-target" \
  cargo build --manifest-path linux/Cargo.toml --release --locked
toolbox run --container desktop-collections-dev env CARGO_TARGET_DIR="$PWD/build/gpui-target" \
  cargo test --manifest-path linux/Cargo.toml --release --locked
```

Build prerequisites on Fedora 45: `rust`, `cargo`, `rustfmt`, `clippy`, `gcc`, `pkgconf-pkg-config`, `wayland-devel`, `fontconfig-devel`, `vulkan-loader-devel`, `libxkbcommon-devel`, and `libxcb-devel`.

Run on a KDE Plasma Wayland session:

```sh
build/gpui-target/release/desktop-collections --settings
build/gpui-target/release/desktop-collections --switcher
build/gpui-target/release/desktop-collections --daemon
```

An existing Desktop Collections session receives subsequent CLI commands (`--settings`, `--switcher`, `--route <url>`, `--enable-shortcuts`, `--disable-shortcuts`, `--quit`) over `io.github.Konermann.DesktopCollections` without starting a second GPU/Wayland instance.

## Per-user install and uninstall

For day-to-day rebuilds from a checkout (compile in Toolbx/host, run unit tests, install the binary, and automatically restart Desktop Collections):

```sh
./linux/rebuild.sh            # rebuild, test, install, and restart in background
./linux/rebuild.sh --settings # same, and reopen Settings after restarting
```

To stage or configure manually:

```sh
python3 linux/setup.py install build/gpui-target/release/desktop-collections
python3 linux/setup.py shortcuts on
python3 linux/setup.py autostart on
python3 linux/setup.py links-enable web editor application
```

Upgrading from an older hybrid Qt/GPUI installation automatically replaces the installed launcher with the single pure-Rust binary and removes obsolete `desktop-collections-qt`, `desktop-collections-gpui`, and `desktop-collections-platform` binaries while keeping `~/.config/desktop-collections/` intact.

To revert link handlers or uninstall completely (preserving local settings in `${XDG_CONFIG_HOME:-~/.config}/desktop-collections`):

```sh
python3 linux/setup.py links-disable
python3 linux/setup.py shortcuts off
python3 linux/setup.py autostart off
python3 linux/setup.py uninstall
```

## Switcher controls

| Input | Result |
| --- | --- |
| Global switcher shortcut (`Meta+Tab` default) | Open on the active collection, or advance through its items |
| `Tab`, `Shift+Tab`, `Left`, `Right`, wheel | Step through the focused row |
| `Up` and `Down` | Browse collections |
| `Alt` and `Alt+1–9, 0` | Enter the separate Quick Access row or select an item in it |
| `Ctrl` | Return from Quick Access |
| `1–9, 0` | Select items 1 through 10 |
| Letters and `Backspace` | Filter and edit the ranked search |
| `Enter` or click | Focus the selected window or launch its desktop entry |
| `Esc` or click outside (including secondary displays) | Dismiss and restore prior focus when the window is still available |
| `Ctrl+M` and `Ctrl+P` | Move the selected window to the indicated desktop or pin it to All Desktops |

## Interface coverage

| Surface | Linux behavior |
| --- | --- |
| Collection switcher | Centered active row with quieter neighbors, optional Quick Access and connecting lines, themed icons, keyboard positions, compact desktop/output codes, hover feedback with tooltips, and selected window context. Red marks remote placement or cross-collection results; green marks local windows with another usual assignment; blue marks running Quick Access apps. |
| Workspace · Collections | Add, remove, double-click inline rename (or `✎`), reorder, apply, cycle, and restore collections. Native KWin virtual desktop automation (`Refresh Displays`, `Reset Desktop Assignments`, `Match Virtual Desktops`) in both shared and independent-output modes. Full text editing with selection, clipboard, word navigation, and undo/redo. |
| Workspace · App Switcher | Running and installed app grids, multi-app batch assignment, Quick Access, Search Only, named collection membership, Window per Collection, All Desktops, hidden apps, and app inspector (display name, window identity match, desktop-entry New Window action). |
| Workspace · Activity | Salted local tracking, total and last activation, accent-colored app usage bars, seven-day chart with hover tooltips, per-app clear, and clear-all. |
| Preferences · General | Per-user login startup, live System/Light/Dark appearance, Automatically Manage Virtual Desktops, navigation & window policies, Quick Access display mode, Fit-to-Space and Usage-Based size ranges with live previews, background-mode toggle, Restart, explicit Quit (`Ctrl+Q`), and option reset. |
| Preferences · Shortcuts | Record, manual `Type…` entry with canonical `Meta+Ctrl+…` normalization, reset, clear, inline KDE conflict callout with explicit opt-in Reassign, and one-click access to Plasma Keyboard Settings. Defaults: `Meta+Tab` (switcher) and `Meta+Ctrl+Up` (Open Settings toggle). |
| Preferences · Link Routing | Explicit reversible MIME handler setup for web (`http`/`https`), editors (`vscode`/`vscodium`/`cursor`), and allowlisted `desktop-collections://` application links, plus payload sanitization policy. |
| Advanced · Space Diagnostics | Live KWin protocol readiness, activity, active window, exact window UUIDs, virtual desktops, display logical geometry and fractional scales, filters, copy, and KDE Virtual Desktops panel shortcut. |

## Verification & performance

Verified on Fedora 45 (`x86_64`), KDE Plasma / KWin `6.8.4`, NVIDIA RTX 3070 Ti (Vulkan), SELinux enforcing, in a disposable dual-output KWin Wayland session (`Virtual-0` at `1800 × 1125` 1× and `Virtual-1` at `1440 × 900` 1.25×) with synthetic native Wayland apps, isolated XDG directories, and a private session bus:

- **Dynamic runtime dependencies (`ldd`)**: `libc`, `libm`, `libgcc_s`, `libxkbcommon` only (zero Qt, QML, KF6, LayerShellQt, or `libstdc++`).
- **Wayland protocol verification**: All request and event wire opcodes in `linux/protocols/*.xml` verified 100% identical against system Plasma Wayland protocol definitions (`plasma-window-management` v21, `plasma-virtual-desktop` v4, `kde-output-device-v2` v26).
- **Verified workflows**: Single-instance D-Bus service (`/DesktopCollections`, `/StatusNotifierItem`, `/MenuBar`), CLI forwarding (5.2 ms), KGlobalAccel registration & release, live `kdeglobals` theme/icon reload, independent outputs (`PerOutputVirtualDesktops=true`), 1× and 1.25× switcher rendering, exact cross-desktop UUID window focus, app launch → KWin map → focus, allowlisted `desktop-collections://` and `vscode://` → `vscodium://` link routing, atomic `0600` persistence, and clean `--quit` D-Bus release.

| Metric (Fedora 45 / KWin 6.8.4 / RTX 3070 Ti Vulkan) | Pure Rust + GPUI 0.3.0 | Previous Hybrid (GPUI + Qt Companion) | Previous Qt Edition |
| --- | ---: | ---: | ---: |
| Warm 1× switcher `first_frame_us`, median / p95 (20 opens) | **0.73 / 0.88 ms** (0.64 ms min) | 1.72 / 2.00 ms | 5.01 / 5.53 ms |
| Warm 1.25× switcher `first_frame_us`, median / p95 (20 opens) | **0.82 / 0.90 ms** (0.66 ms min) | 1.81 / 2.20 ms | 5.01 / 5.53 ms |
| First daemon switcher open `first_frame_us` (1×) | **2.80 ms** | 6.88 ms | 66.76 ms |
| Switcher advance `highlight_us`, median / p95 | **0.49 / 0.63 ms** | 0.77 / 2.50 ms | 12.37 / 14.72 ms |
| Exact cross-desktop Wayland window focus, median | **1.43 ms** | 1.95 ms | 14.97 ms |
| Process-cold `--switcher` startup, median | **241.0 ms** | 247.8 ms | 391.6 ms |
| Steady-state `Private_Dirty` memory (after 20 opens + Settings) | **46.1 MiB** | 53.6 MiB | 97.2 MiB |
| Release executable footprint | **30 MiB (single binary)** | 28 + 1.4 MiB (2 binaries) | 1.2 MiB (+ Qt/KF6) |

An unlocked physical-output pass and an interactive screen-reader pass remain open; the switcher and Settings expose accessible roles, names, selection, and toggle states via AccessKit.

### Preview captures

- [Collection overlay](previews/overlay-collection.png) · [Quick Access over a test window](previews/overlay-quick.png) · [Cross-collection search](previews/overlay-search.png) · [Light appearance](previews/overlay-light.png) · [1.25× output](previews/overlay-fractional.png)
- [Collections](previews/settings-collections.png) · [App Switcher](previews/settings-apps.png) · [Window assignment grids](previews/settings-app-grids.png) · [Activity](previews/settings-activity.png)
- [General](previews/settings-general.png) · [Live icon sizing](previews/settings-sizing.png) · [Shortcuts](previews/settings-shortcuts.png) · [Link Routing](previews/settings-links.png) · [Space Diagnostics](previews/settings-diagnostics.png)
