# Contributing to Desktop Collections

## Branching & Pull Request Workflow
- **`main`** is the stable, releasable branch — **only complete version releases** are merged into `main`.
- **`dev`** is the integration branch for completed development work.
- Do active development on platform-scoped branches created from `dev` (`dev-mac-gemini` for macOS features, `dev-linux-gemini` for Linux/KDE features, or descriptive branches from `dev`). Once work is finished and verified, merge it into `dev`.
- Merge `dev` into `main` only when preparing a complete, versioned release (with updated `VERSION` and `CHANGELOG.md`) after required GitHub Actions checks pass (`Repository CI`, plus `macOS CI` and/or `Linux CI` depending on changed paths).
- Never bypass failing quality gates or force-push `main` or `dev`.

## Monorepo Boundaries
- Keep macOS implementation, build scripts, tests, resources, and docs inside `macos/`.
- Keep Linux implementation, build scripts, tests, packaging, and docs inside `linux/`.
- Keep shared behavioral specifications, language-neutral test fixtures, and brand assets inside `shared/`. Do not introduce unnecessary cross-platform runtime abstractions.
- Read the root [`AGENTS.md`](AGENTS.md) and the platform-specific `macos/AGENTS.md` or `linux/AGENTS.md` before making structural changes.

## Local Checks Before Opening a Pull Request
1. Run repo-wide checks:
   ```sh
   sh scripts/check_sensitive_data.sh
   python3 scripts/check_versions.py --platform all
   python3 scripts/validate_shared_fixtures.py
   git diff --check
   ```
2. Run the quality gate for every platform you touched:
   - macOS: `sh macos/scripts/check_quality.sh` (set `DESKTOP_COLLECTIONS_ALLOW_ADHOC=1` only if ad-hoc signing is intentional)
   - Linux: `bash linux/scripts/check_quality.sh`
3. Record user-visible changes under `## [Unreleased]` in `macos/CHANGELOG.md` and/or `linux/CHANGELOG.md`.

## Security & Privacy
- Never commit secrets, certificates, signing keys, `.dmg` images, local `settings.json` / usage files, personal home paths, or email addresses.
- Keep user configuration migrations backward-compatible and non-destructive.
