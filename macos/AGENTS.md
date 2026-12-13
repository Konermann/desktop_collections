# macOS Platform Instructions (macos/AGENTS.md)

These instructions apply to all work under `macos/` in addition to the root `AGENTS.md`.

## Stack and Layout
- Native Swift / AppKit / SwiftUI targeting Apple Silicon (`arm64-apple-macos13.0`).
- `macos/Sources/DesktopCollections/` — Application source organized by feature (`App/`, `Collections/`, `Links/`, `Onboarding/`, `Settings/`, `Shared/`, `Spaces/`, `Statistics/`, `Switcher/`, `System/`).
- `macos/Tests/DesktopCollectionsLogicTests/` — Fast pure-logic test suite compiled directly via `macos/scripts/run_logic_tests.sh`.
- `macos/Resources/` — `DesktopCollections-Info.plist`, `DesktopCollections.entitlements`, `DesktopCollections.icns`.
- `macos/scripts/` — Quality gate, logic test runner, release bundle verifier, and icon generator.
- `macos/docs/` — Installation, user documentation, code quality rules, release signing/notarization guide, and architecture docs.

## Architecture & Code Quality Rules
- **No `AppDelegate` extensions.** Keep behavior on owning coordinators/controllers (`AppCoordinator`, `SwitcherCoordinator`, `SettingsWindowCoordinator`, etc.).
- **500-line Swift file limit.** Keep Swift files at or below 500 lines (only documented exception: `macos/Sources/DesktopCollections/Spaces/HammerspoonSpaces.swift`). Extract cohesive models, planners, or formatters rather than splitting arbitrarily.
- **Stable bundle identifier:** Never change `CFBundleIdentifier` (`io.github.konermann.desktopcollections`) — macOS Accessibility trust and URL handler registrations depend on it.
- **No App Sandbox:** Required because Accessibility integration and private Spaces diagnostics are incompatible with the Mac App Store sandbox. Keep `com.apple.security.automation.apple-events` and hardened runtime enabled.
- **Pure logic test list:** When adding pure logic Swift files that do not require live AppKit windows or Spaces state, add them to `macos/scripts/run_logic_tests.sh` and cover them in `macos/Tests/DesktopCollectionsLogicTests/`.

## Versioning & Releases
- Single source of truth: `macos/VERSION`.
- Keep `macos/Resources/DesktopCollections-Info.plist` (`CFBundleShortVersionString`) and `macos/CHANGELOG.md` synchronized via `python3 scripts/bump_version.py macos <version>`.
- Release tag format: `macos-vX.Y.Z` (or `macos-vX.Y.Z-(alpha|beta|rc).N`).

## Build & Verification Commands
- Logic tests: `sh macos/scripts/run_logic_tests.sh`
- Build app bundle (`macos/build/Desktop Collections.app`): `./macos/build.sh` (requires local signing identity `Desktop Collections Local Code Signing`, or explicit `DESKTOP_COLLECTIONS_ALLOW_ADHOC=1` for disposable/CI builds)
- Full quality gate: `sh macos/scripts/check_quality.sh`
- Regenerate app icon: `sh macos/scripts/generate_app_icon.sh`
