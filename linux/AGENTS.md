# Linux Platform Instructions (linux/AGENTS.md)

These instructions apply to all work under `linux/` in addition to the root `AGENTS.md`.

## Stack and Layout
- Target: KDE Plasma Wayland (verified on Fedora 45 / KWin 6.8.4 / Qt 6.11 / KF6 6.32 / Rust 1.100).
- Two-process architecture:
  - **KDE Companion (`linux/src/`)**: C++20 / Qt 6 / KF6 (`KGlobalAccel`, `KService`, `KIO`, `KWindowSystem`, `LayerShellQt`, Plasma Wayland protocols). Owns KWin window & virtual desktop management, global shortcuts, desktop-entry launching, link routing, and local XDG persistence. Also serves as the selectable Qt Quick fallback UI (`linux/qml/`).
  - **GPUI Frontend (`linux/gpui/`)**: Rust + pinned Zed GPUI (`ce8287d2db6a529656c58b26161187b499652caf`) communicating with the companion over bounded JSON lines on private close-on-exec pipes. Renders the low-latency LayerShell switcher overlay and the seven-page Settings interface.
  - **Vendored Apache-2.0 GPUI crates (`linux/gpui/vendor/`)**: `gpui_linux` (single-slot pooled layer surface + `zwp_keyboard_shortcuts_inhibit_manager_v1` while overlay is open) and `gpui_wgpu` (Vulkan-first init + shared pipeline reuse). Keep vendor READMEs and `THIRD_PARTY_NOTICES.md` accurate when modifying vendored crates.
- `linux/tests/model_test.cpp` — QtTest unit suite, including shared behavioral vectors from `shared/fixtures/`.
- `linux/setup.py` — Reversible per-user installer, frontend selector (`gpui`/`qt`), autostart/MIME handler manager, and auto-restart helper.
- `linux/rebuild.sh` — Local Toolbx rebuild, test, install, and auto-restart script.
- `linux/scripts/` — Quality gate (`check_quality.sh`) and reproducible release packager (`package_release.sh`).

## Safety & Verification Boundaries
- Build inside the rootless Fedora Toolbx (`desktop-collections-dev`) or matching Fedora 45 container; use `--locked` for all Cargo builds and tests.
- Run routine GUI verification in a **disposable KWin Wayland session** (`kwin_wayland --virtual --no-lockscreen --xwayland`) with isolated temporary `XDG_*` paths and a private D-Bus session.
- Preserve SELinux enforcing mode and compositor input permissions.
- Never silently overwrite user KDE global shortcuts or MIME associations; exercise production setup/rollback strictly through the explicit reversible `linux/setup.py` path (and only when explicitly requested).
- Never commit personal paths, local settings, or `build/`/`dist/` artifacts.

## Versioning & Releases
- Single source of truth: `linux/VERSION`.
- `linux/CMakeLists.txt` reads `linux/VERSION` directly; keep `linux/gpui/Cargo.toml`, `linux/gpui/Cargo.lock`, and `linux/CHANGELOG.md` synchronized via `python3 scripts/bump_version.py linux <version>`.
- Release tag format: `linux-vX.Y.Z` (or `linux-vX.Y.Z-(alpha|beta|rc).N`).

## Build & Verification Commands
- Full Linux quality gate (format, lint, CMake build, CTest, Cargo release build, Cargo tests, version/fixture/security checks):
  - `bash linux/scripts/check_quality.sh`
- Package reproducible release tarball + SHA-256:
  - `bash linux/scripts/package_release.sh`
- Local Toolbx rebuild, test, install, and restart:
  - `./linux/rebuild.sh` (or `./linux/rebuild.sh --settings`)
- Format Rust code before committing:
  - `cargo fmt --manifest-path linux/gpui/Cargo.toml`
