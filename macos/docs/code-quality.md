# Code Quality Notes

## File Size Target

Desktop Collections now treats roughly 500 lines as the normal upper bound for Swift source files. When a file approaches that size, prefer extracting a named model, formatter, controller, renderer, or service before adding more behavior.

Current intentional exception:

- `macos/Sources/DesktopCollections/Spaces/HammerspoonSpaces.swift`: private SkyLight/CoreDock compatibility wrapper for the Hammerspoon-style Spaces API surface.

This file stays larger than the normal target because related private symbol loading, raw dictionary decoding, AX Mission Control fallback behavior, and Spaces command behavior are tightly coupled to the same unstable macOS API boundary. Splitting it prematurely would spread private API assumptions across more files without making the rest of the app easier to reason about.

The preferred future extraction is not arbitrary line splitting. Extract only when a stable boundary appears, for example:

- private symbol loading into a `SkyLightSymbolResolver`;
- raw managed-space dictionary decoding into pure parser functions;
- Mission Control AX tree formatting into a standalone diagnostic formatter.

## Test Setup Direction

`macos/scripts/run_logic_tests.sh` is intentionally small and fast, but it still maintains a manual source list. Keep adding pure logic files there when they do not require live AppKit windows, Accessibility permission, Dock injection, or real Spaces state.

Longer term, move the logic tests to a Swift Package or XCTest target once the source graph has enough pure modules to justify the extra project structure. Until then, avoid testing live macOS integration behavior in the logic harness; isolate it behind pure formatters, planners, state machines, and model builders.

## Local Quality Gate

Run `sh macos/scripts/check_quality.sh` before handing off larger changes. It verifies the current architecture rules:

- no `AppDelegate` extensions, so application behavior stays with an owning coordinator or controller;
- no Swift files above 500 lines, except `HammerspoonSpaces.swift`;
- no tracked `.dmg` installer artifacts;
- no whitespace errors in the current diff;
- no tracked secrets or personal data (`scripts/check_sensitive_data.sh`);
- `macos/VERSION`, `macos/Resources/DesktopCollections-Info.plist`, and `macos/CHANGELOG.md` are synchronized;
- all lightweight logic tests pass;
- the app builds and passes bundle verification (`macos/scripts/check_release_bundle.sh`).

The gate is intentionally fast enough for development and also runs in GitHub Actions with ad-hoc signing. If it starts failing because a new architectural rule is needed, update this document and the script together so the repo's quality bar stays executable rather than tribal knowledge.
