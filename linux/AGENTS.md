# Linux Platform Instructions (linux/AGENTS.md)

These instructions apply to all work under `linux/` in addition to the root `AGENTS.md`.

## Stack and Layout
- Target: KDE Plasma Wayland (verified on Fedora 45 / KWin 6.8.4 / Rust 1.100).
- Single-binary pure-Rust architecture (`linux/Cargo.toml` -> `desktop-collections`, zero Qt/QML/C++/KF6/CMake/JSON-IPC dependencies):
  - **GPUI UI (`linux/src/main.rs`, `overlay.rs`, `platform.rs`, `style.rs`, `settings/`)**: Standalone GPUI `0.3.0` rendering the low-latency LayerShell switcher overlay and seven-page Settings interface, communicating with the in-process controller via typed `UiCommand` / `Event` channels.
  - **Pure-Rust KDE/Wayland Backend (`linux/src/backend/`)**:
    - `controller.rs` — Single-process reactive controller (switcher state machine, window focus/launch/move/pin operations, virtual desktop reconciliation, link queue, setup helper integration).
    - `kwin.rs` & `plasma_protocols.rs` + `linux/protocols/` — Native Wayland client (`wayland-client` + `wayland-scanner`) binding `org_kde_plasma_window_management` (v17..=21), `org_kde_plasma_virtual_desktop_management` (v2..=4), `kde_output_device_registry_v2`, `zxdg_output_manager_v1`, `kde_output_order_v1`, `kde_primary_output_v1`, and zero-GPU `wl_shm` + `wp_viewport` + `zwlr_layer_shell_v1` secondary-monitor click shields; plus `zbus 6` monitors for `org.kde.ActivityManager` and fail-closed `org.freedesktop.ScreenSaver`, and `inotify` on `kwinrc`.
    - `shortcuts.rs` — Direct `zbus 6` client for `org.kde.kglobalaccel` (registration, conflict detection, opt-in reassignment, `setInactive` on shutdown, `globalShortcutPressed` / `yourShortcutsChanged` signals).
    - `dbus_service.rs` — Single-instance D-Bus service (`io.github.Konermann.DesktopCollections` at `/DesktopCollections`), Plasma system tray (`org.kde.StatusNotifierItem` + `com.canonical.dbusmenu`), desktop notifications (`org.freedesktop.Notifications`), and live appearance/icon theme monitoring (`org.freedesktop.portal.Settings` + `kdeglobals` `inotify`).
    - `desktop_entries.rs` — Pure-Rust XDG `.desktop` scanner, `Exec=` field-code expansion, detached `setsid` launcher with `XDG_ACTIVATION_TOKEN`, and `inotify` live directory watcher.
    - `model.rs`, `preferences.rs`, `links.rs`, `tests.rs` — Core data model, atomic `0600` XDG persistence (`settings.json`, `usage.json`), link sanitization & routing, and unit + shared-fixture tests (`shared/fixtures/`).
  - **Vendored Apache-2.0 GPUI `0.3.0` crates (`linux/vendor/`)**: `gpui_platform_linux` (single-slot pooled layer surface, `zwp_keyboard_shortcuts_inhibit_manager_v1`, Wayland activation token helpers) and `gpui_renderer_wgpu` (Vulkan-first init, shared pipeline reuse, deferred first-frame swapchain). Keep vendor READMEs and `THIRD_PARTY_NOTICES.md` accurate when modifying vendored crates.
- `linux/setup.py` — Reversible per-user installer, autostart/MIME handler manager, and auto-restart helper.
- `linux/rebuild.sh` — Local Toolbx/host Cargo rebuild, test, install, and auto-restart script.
- `linux/scripts/` — Quality gate (`check_quality.sh`), crate license audit (`check_licenses.py`), and reproducible release packager (`package_release.sh`).

## Safety & Verification Boundaries
- Build inside the rootless Fedora Toolbx (`desktop-collections-dev`) or matching Fedora 45 container; use `--locked` for all Cargo builds and tests.
- Run routine GUI verification in a **disposable KWin Wayland session** (`kwin_wayland --virtual --no-lockscreen --xwayland`) with isolated temporary `XDG_*` paths and a private D-Bus session.
- Preserve SELinux enforcing mode and compositor input permissions.
- Keep all dependencies permissively licensed (verified by `linux/scripts/check_licenses.py`) and zero Qt/KF6/C++ libraries linked (verified by `ldd` in `check_quality.sh`).
- Never silently overwrite user KDE global shortcuts or MIME associations; exercise production setup/rollback strictly through the explicit reversible `linux/setup.py` path (and only when explicitly requested).
- Never commit personal paths, local settings, or `build/`/`dist/` artifacts.

## Versioning & Releases
- Single source of truth: `linux/VERSION`.
- Keep `linux/Cargo.toml`, `linux/Cargo.lock`, and `linux/CHANGELOG.md` synchronized via `python3 scripts/bump_version.py linux <version>`.
- Release tag format: `linux-vX.Y.Z` (or `linux-vX.Y.Z-(alpha|beta|rc).N`).

## Build & Verification Commands
- Full Linux quality gate (format, clippy, license audit, Cargo release build, `ldd` check, Cargo tests, version/fixture/security checks):
  - `bash linux/scripts/check_quality.sh`
- Package reproducible release tarball + SHA-256:
  - `bash linux/scripts/package_release.sh`
- Local Toolbx rebuild, test, install, and restart:
  - `./linux/rebuild.sh` (or `./linux/rebuild.sh --settings`)
- Format Rust code before committing:
  - `cargo fmt --manifest-path linux/Cargo.toml`
