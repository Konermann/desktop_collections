# Releasing — macOS

Desktop Collections macOS releases are arm64-only, Developer ID signed, hardened, notarized, and stapled. GitHub Actions (`.github/workflows/macos-release.yml`) publishes a ZIP archive, SHA-256 checksum, and generated release notes when a `macos-v*` tag is pushed.

See also the [cross-platform versioning and release guide](../../docs/releasing.md).

## Repository Secrets

Configure these GitHub Actions secrets before creating a macOS release:

- `MACOS_CERTIFICATE`: base64-encoded Developer ID Application `.p12`.
- `MACOS_CERTIFICATE_PASSWORD`: password used when exporting the `.p12`.
- `KEYCHAIN_PASSWORD`: temporary CI keychain password.
- `DEVELOPER_ID_APPLICATION`: complete signing identity, such as `Developer ID Application: Name (TEAMID)`.
- `APPLE_ID`: Apple ID used for notarization.
- `APPLE_TEAM_ID`: Apple Developer team identifier.
- `APPLE_APP_SPECIFIC_PASSWORD`: app-specific password for notarization.

Do not commit certificates, passwords, API keys, or provisioning profiles. The repository ignores common signing-material formats.

## Publish a Version

1. Bump the macOS version on a short-lived branch from `main` via `python3 scripts/bump_version.py macos <X.Y.Z>` (or `<X.Y.Z>-rc.1` for a prerelease) and curate `macos/CHANGELOG.md`.
2. Run `sh macos/scripts/check_quality.sh` locally and merge the PR into `main` once CI passes.
3. Create and push an annotated semantic version tag on `main`, for example `macos-v0.1.0` (or `macos-v0.2.0-rc.1`).
4. Watch the **macOS Release** workflow finish signing, notarizing, stapling, and publishing `Desktop-Collections-macos-<version>-arm64.zip` and its `.sha256` checksum.
5. Download the published ZIP and verify first launch on a Mac that has not trusted a development build.

The workflow verifies that the tag matches `macos/VERSION`, stamps `CFBundleShortVersionString` from `macos/VERSION`, sets `CFBundleVersion` from the GitHub Actions run number, and extracts release notes from `macos/CHANGELOG.md`. It can also be run manually via `workflow_dispatch` for an existing tag.

## Entitlements

The release uses the hardened runtime and `macos/Resources/DesktopCollections.entitlements`. The Apple Events entitlement is required because collection-aware link and new-window routing sends typed URL or reopen events to user-selected applications.

Desktop Collections is not App Sandbox enabled. It is distributed directly because Accessibility integration and the undocumented native Spaces diagnostics are incompatible with the Mac App Store sandbox model.
