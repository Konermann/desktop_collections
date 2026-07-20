# Releasing

Desktop Collections releases are arm64-only, Developer ID signed, hardened, notarized, and stapled. GitHub Actions publishes a ZIP and SHA-256 checksum when a version tag is pushed.

## Repository Secrets

Configure these Actions secrets before creating a release:

- `MACOS_CERTIFICATE`: base64-encoded Developer ID Application `.p12`.
- `MACOS_CERTIFICATE_PASSWORD`: password used when exporting the `.p12`.
- `KEYCHAIN_PASSWORD`: temporary CI keychain password.
- `DEVELOPER_ID_APPLICATION`: complete signing identity, such as `Developer ID Application: Name (TEAMID)`.
- `APPLE_ID`: Apple ID used for notarization.
- `APPLE_TEAM_ID`: Apple Developer team identifier.
- `APPLE_APP_SPECIFIC_PASSWORD`: app-specific password for notarization.

Do not commit certificates, passwords, API keys, or provisioning profiles. The repository ignores common signing-material formats.

## Publish a Version

1. Update and verify release notes as needed.
2. Run `sh scripts/check_quality.sh` locally.
3. Create and push a semantic version tag, for example `v0.1.0`.
4. Watch the Release workflow finish signing, notarizing, stapling, and publishing the app.
5. Download the published ZIP and verify first launch on a Mac that has not trusted a development build.

The workflow takes the user-facing version from the tag and the bundle build number from the GitHub Actions run number. It can also be run manually for an existing tag.

## Entitlements

The release uses the hardened runtime and `Resources/DesktopCollections.entitlements`. The Apple Events entitlement is required because collection-aware link and new-window routing sends typed URL or reopen events to user-selected applications.

Desktop Collections is not App Sandbox enabled. It is distributed directly because Accessibility integration and the undocumented native Spaces diagnostics are incompatible with the Mac App Store sandbox model.
