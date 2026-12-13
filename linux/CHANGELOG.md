# Changelog — Linux (Fedora KDE Plasma Wayland)

All notable changes to Desktop Collections for Linux (KDE Plasma Wayland) are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this platform uses independent [Semantic Versioning](https://semver.org/spec/v2.0.0.html) released under `linux-vX.Y.Z` tags.

## [Unreleased]

## [0.1.0] - 2026-12-13

### Added
- Native KDE Plasma Wayland companion (`desktop-collections-platform`) integrating with KWin window management, virtual desktop management, KGlobalAccel global shortcuts, KService/KIO application launching, and reversible per-user MIME link routing.
- Accelerated Rust/GPUI switcher overlay and full seven-page Settings interface (`desktop-collections-gpui`) with Vulkan-first rendering, pooled Wayland layer surface (`< 4 ms` warm switcher open), live System/Light/Dark appearance, hover states/tooltips, full text editing, double-click inline collection rename, and accent-colored Activity charts.
- Automatic KWin virtual desktop creation/removal and equalization (`Match Virtual Desktops`) in both shared and independent-output modes.
- Wayland global shortcut inhibition (`zwp_keyboard_shortcuts_inhibit_manager_v1`) while the switcher overlay is open so bare `Meta` does not open Plasma's Application Launcher during tab-switching.
- Interactive Shortcuts editor with recording, auto-focused manual `Type…` entry, canonical `Meta+Ctrl+…` normalization, reset/disable controls, inline KDE conflict detection with explicit opt-in reassignment, and one-click access to Plasma Keyboard Settings.
- Explicit quit controls (`Quit` button, `Ctrl+Q`, Maintenance quit, and background-mode toggle) alongside reversible per-user setup (`linux/setup.py`), Qt fallback rollback, and one-command Toolbx rebuild/auto-restart (`linux/rebuild.sh`).
