# Versioning and Release Process

Desktop Collections releases **macOS** and **Linux** independently using [Semantic Versioning 2.0.0](https://semver.org/) from `main`. Ongoing work is developed on `dev-mac-gemini` (macOS) and `dev-linux-gemini` (Linux/KDE) and integrated into `dev`; only complete version releases are merged from `dev` into `main`.

## Single Source of Truth & Tags

| Platform | Version File | Synced Manifests | Changelog | Tag Format |
| --- | --- | --- | --- | --- |
| **macOS** | [`macos/VERSION`](../macos/VERSION) | `macos/Resources/DesktopCollections-Info.plist` (`CFBundleShortVersionString`, also stamped by `macos/build.sh`) | [`macos/CHANGELOG.md`](../macos/CHANGELOG.md) | `macos-vX.Y.Z` |
| **Linux** | [`linux/VERSION`](../linux/VERSION) | `linux/CMakeLists.txt` (reads `VERSION` directly), `linux/gpui/Cargo.toml`, `linux/gpui/Cargo.lock` | [`linux/CHANGELOG.md`](../linux/CHANGELOG.md) | `linux-vX.Y.Z` |

### Release Channels
- **Stable channel**: `X.Y.Z` (tags `macos-vX.Y.Z`, `linux-vX.Y.Z`). Published as a standard GitHub Release.
- **Prerelease channels**: explicit `alpha`, `beta`, or `rc` suffixes:
  - `X.Y.Z-alpha.N`
  - `X.Y.Z-beta.N`
  - `X.Y.Z-rc.N`
  - Tags `macos-vX.Y.Z-rc.1`, `linux-vX.Y.Z-beta.1`, etc. Release workflows automatically mark these GitHub Releases with `--prerelease`.

Both release workflows strictly verify that the pushed tag matches the platform's `VERSION` file and has a populated `## [X.Y.Z]` entry in its `CHANGELOG.md`.

## Step-by-Step Release Procedure

1. **Finalize completed features in `dev` and bump the version for release**:
   ```sh
   git checkout dev && git pull --ff-only origin dev
   python3 scripts/bump_version.py linux 0.2.0
   ```
   (Use `macos` instead of `linux` for macOS releases, or e.g. `0.2.0-rc.1` for a prerelease.)
2. **Finalize changelog notes**:
   Review and curate the new `## [X.Y.Z] - YYYY-MM-DD` section in `macos/CHANGELOG.md` or `linux/CHANGELOG.md`.
3. **Verify locally and merge the complete version release from `dev` into `main` via Pull Request**:
   ```sh
   python3 scripts/check_versions.py --platform all --require-changelog
   # Run the platform quality gate (macos/scripts/check_quality.sh or linux/scripts/check_quality.sh)
   ```
   Push `dev`, open a release PR from `dev` into `main`, wait for CI checks to pass, and merge.
4. **Create and push the annotated release tag on the merged `main` commit**:
   ```sh
   git checkout main && git pull --ff-only origin main
   git tag -a linux-v0.2.0 -m "Desktop Collections for Linux 0.2.0"
   git push origin linux-v0.2.0
   ```
   (For macOS: `macos-v0.2.0`.)
5. **Monitor the automated release pipeline**:
   - Pushing `macos-v*` triggers `.github/workflows/macos-release.yml`.
   - Pushing `linux-v*` triggers `.github/workflows/linux-release.yml`.
   - Both workflows can also be re-run manually via `workflow_dispatch` for an existing tag.

## Generated Artifacts & Release Notes

Each release automatically publishes:
- **Release notes**: extracted from `<platform>/CHANGELOG.md` plus a scoped commit summary since the previous `<platform>-v*` tag via `scripts/extract_release_notes.py`.
- **macOS artifacts**:
  - `Desktop-Collections-macos-<version>-arm64.zip` (Developer ID signed, hardened runtime, notarized, and stapled when Apple signing secrets are configured; otherwise ad-hoc signed with hardened runtime)
  - `Desktop-Collections-macos-<version>-arm64.zip.sha256`
  - Every `macOS CI` run on `main`, `dev`, and pull requests also uploads a downloadable `macos-arm64-build` workflow artifact.
- **Linux artifacts**:
  - `desktop-collections-linux-<version>-x86_64.tar.gz` (reproducible archive containing `bin/desktop-collections-gpui`, `bin/desktop-collections-platform`, `bin/desktop-collections-setup`, `install.sh`, licenses, and changelog)
  - `desktop-collections-linux-<version>-x86_64.tar.gz.sha256`
  - `desktop-collections-linux-<version>-x86_64.tar.gz.sha256.asc` (optional detached GPG signature when GPG secrets are configured)

## Signing & Notarization Prerequisites

### macOS (Optional Developer ID Signing & Notarization for `macos-release.yml`)
Configure all 7 GitHub Actions repository secrets to produce Developer ID signed, notarized, and stapled macOS releases:
- `MACOS_CERTIFICATE`: base64-encoded Developer ID Application `.p12`
- `MACOS_CERTIFICATE_PASSWORD`: password for the `.p12`
- `KEYCHAIN_PASSWORD`: ephemeral CI keychain password
- `DEVELOPER_ID_APPLICATION`: full signing identity (`Developer ID Application: Name (TEAMID)`)
- `APPLE_ID`: Apple ID for `notarytool`
- `APPLE_TEAM_ID`: Apple Developer Team ID
- `APPLE_APP_SPECIFIC_PASSWORD`: app-specific password for notarization

If none of these 7 secrets are configured, `macos-release.yml` automatically publishes an ad-hoc signed arm64 ZIP + SHA-256 release with first-launch Gatekeeper instructions in the release notes. If only a subset of the 7 secrets is configured, the workflow fails fast with the exact missing names so a partial signing setup is never silently downgraded. See [`macos/docs/releasing.md`](../macos/docs/releasing.md) for entitlements and certificate details.

### Linux (Optional Detached Checksum Signing for `linux-release.yml`)
Linux release archives always include verified `SHA-256` checksums. To also attach an ASCII-armored detached GPG signature (`.sha256.asc`), configure:
- `LINUX_GPG_PRIVATE_KEY`: ASCII-armored GPG private signing key
- `LINUX_GPG_PASSPHRASE`: passphrase for the signing key (if encrypted)

If `LINUX_GPG_PRIVATE_KEY` is omitted, `linux-release.yml` logs a notice and publishes the archive and `.sha256` checksum without `.asc`.
