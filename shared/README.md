# Shared Assets, Specifications, and Fixtures

`shared/` holds cross-platform artifacts that describe **what** Desktop Collections does without forcing shared runtime abstractions onto the native macOS (`macos/`) and Linux (`linux/`) implementations.

## What belongs here
- **`shared/assets/`** — Brand assets and vector sources shared across platforms (for example `icon.svg`).
- **`shared/specs/`** — Behavioral specifications defining cross-platform parity for collections, switcher search/layout, link routing security, and local activity/privacy guarantees.
- **`shared/fixtures/`** — Language-neutral JSON test vectors consumed by platform test suites and verified in CI by `scripts/validate_shared_fixtures.py`.

## What does NOT belong here
- Compiled code or cross-platform UI/IPC wrappers. macOS remains native Swift/AppKit/SwiftUI under `macos/`, and Linux remains native C++/Qt/KDE + Rust/GPUI under `linux/`.
- Platform-specific compositor/OS workarounds (SkyLight/Mission Control on macOS, KWin/LayerShell/KGlobalAccel on Linux).
