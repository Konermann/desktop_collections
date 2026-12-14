# Changelog — Linux (Fedora KDE Plasma Wayland)

All notable changes to Desktop Collections for Linux (KDE Plasma Wayland) are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this platform uses independent [Semantic Versioning](https://semver.org/spec/v2.0.0.html) released under `linux-vX.Y.Z` tags.

## [Unreleased]

### Changed
- Migrated Linux to a single-binary, 100% pure-Rust implementation on standalone GPUI `0.3.0` (`desktop-collections`), eliminating Qt, QML, C++, KF6 application dependencies, CMake, the Qt fallback UI, and two-process JSON pipe IPC.
- Replaced the C++/Qt companion with native Rust Wayland/KWin protocol bindings (`org_kde_plasma_window_management` v21, `org_kde_plasma_virtual_desktop_management` v4, `kde_output_device_registry_v2`, `zxdg_output_manager_v1`, `kde_output_order_v1`, `kde_primary_output_v1`, `zwlr_layer_shell_v1` `wl_shm` click shields), direct `zbus 6` D-Bus integration (`org.kde.kglobalaccel`, single-instance session API, `org.kde.StatusNotifierItem` + `com.canonical.dbusmenu` tray, `org.freedesktop.Notifications`, `org.freedesktop.portal.Settings`, fail-closed `org.freedesktop.ScreenSaver`, `org.kde.ActivityManager`), and a pure-Rust XDG `.desktop` scanner and launcher.
- Reduced warm switcher `first_frame_us` latency on Fedora 45 / KWin 6.8.4 to **0.73 ms** median at 1× and **0.82 ms** median at 1.25×, switcher advance highlight latency to **0.49 ms** median, and exact cross-desktop Wayland window focus to **1.43 ms** median while preserving full feature parity and on-disk configuration compatibility (`settings.json`, `usage.json`, `links-state.json`).
- Simplified Linux CI, release packaging, `linux/setup.py`, and `linux/rebuild.sh` to single-binary pure-Rust builds with automated license and `ldd` runtime-dependency verification.

## [0.1.0] - 2026-12-13

### Added
- Native KDE Plasma Wayland companion (`desktop-collections-platform`) integrating with KWin window management, virtual desktop management, KGlobalAccel global shortcuts, KService/KIO application launching, and reversible per-user MIME link routing.
- Accelerated Rust/GPUI switcher overlay and full seven-page Settings interface (`desktop-collections-gpui`) with Vulkan-first rendering, pooled Wayland layer surface (`< 4 ms` warm switcher open), live System/Light/Dark appearance, hover states/tooltips, full text editing, double-click inline collection rename, and accent-colored Activity charts.
- Automatic KWin virtual desktop creation/removal and equalization (`Match Virtual Desktops`) in both shared and independent-output modes.
- Wayland global shortcut inhibition (`zwp_keyboard_shortcuts_inhibit_manager_v1`) while the switcher overlay is open so bare `Meta` does not open Plasma's Application Launcher during tab-switching.
- Interactive Shortcuts editor with recording, auto-focused manual `Type…` entry, canonical `Meta+Ctrl+…` normalization, reset/disable controls, inline KDE conflict detection with explicit opt-in reassignment, and one-click access to Plasma Keyboard Settings.
- Explicit quit controls (`Quit` button, `Ctrl+Q`, Maintenance quit, and background-mode toggle) alongside reversible per-user setup (`linux/setup.py`), Qt fallback rollback, and one-command Toolbx rebuild/auto-restart (`linux/rebuild.sh`).
