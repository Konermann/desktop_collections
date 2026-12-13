# macOS Claude Code Instructions (macos/CLAUDE.md)

Follow [`../AGENTS.md`](../AGENTS.md) and [`AGENTS.md`](AGENTS.md) when working in `macos/`.

## Essential Checks
- Never add `extension AppDelegate` or exceed 500 lines in any Swift file (except `Spaces/HammerspoonSpaces.swift`).
- Never silently change `CFBundleIdentifier` or drop the hardened runtime / Apple Events entitlement.
- Run `sh macos/scripts/check_quality.sh` on macOS (use `DESKTOP_COLLECTIONS_ALLOW_ADHOC=1` only when ad-hoc signing is intentional).
- When running on a non-macOS host, keep Swift source edits minimal and rely on the `macOS CI` (`macos-15`) PR workflow to validate compilation, logic tests, and bundle verification.
