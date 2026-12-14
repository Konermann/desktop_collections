# Repository Instructions (AGENTS.md)

Desktop Collections is a cross-platform monorepo with independent native implementations for macOS (`macos/`) and Linux / KDE Plasma Wayland (`linux/`), plus shared specifications, brand assets, and test fixtures (`shared/`).

## Repository Layout
- `macos/` — Native Swift / AppKit / SwiftUI app, tests, resources, scripts, docs, `VERSION`, and `CHANGELOG.md`. Read `macos/AGENTS.md` when editing macOS files.
- `linux/` — Single-binary pure-Rust + standalone GPUI implementation for KDE Plasma Wayland (native Wayland/KWin protocols, D-Bus/KGlobalAccel, XDG desktop entries), unit tests, scripts, docs, `VERSION`, and `CHANGELOG.md`. Read `linux/AGENTS.md` when editing Linux files.
- `shared/` — Shared behavioral specs (`shared/specs/`), language-neutral test fixtures (`shared/fixtures/`), and vector brand assets (`shared/assets/`). Do **not** introduce shared compiled runtime abstractions across platforms.
- `scripts/` — Repository-wide validation and release tooling (`check_sensitive_data.sh`, `check_versions.py`, `bump_version.py`, `extract_release_notes.py`, `validate_shared_fixtures.py`).
- `docs/` — Repository-wide development, architecture, and release guides.

## Core Principles
- **Preserve native, independent implementations.** Keep OS/compositor integration idiomatic inside `macos/` and `linux/`. When changing cross-platform user-facing behavior, update `shared/specs/` and `shared/fixtures/` as applicable.
- **Preserve existing user configurations.** Never break on-disk `settings.json` / usage compatibility or silently overwrite corrupted user config files.
- **Security & privacy first.** Never commit secrets, certificates, `.dmg` images, local config files, personal paths, or email addresses. All tracked files must pass `sh scripts/check_sensitive_data.sh`.
- **No destructive Git operations or bypassed gates.** Never force-push `main`, rewrite published history, or skip failing quality checks.

## Branching, PR, and Release Workflow
- `main` is the stable, releasable branch — **only complete version releases** are merged into `main`.
- `dev` is the integration branch for completed development work.
- Do day-to-day agent development on platform-scoped branches created from `dev`:
  - macOS features: `dev-mac-gemini`
  - Linux / KDE features: `dev-linux-gemini`
- After a change is finished and verified, merge it into `dev` (via PR or verified merge once CI passes).
- Never force-push `main` or `dev`, rewrite published history, or merge incomplete / unversioned changes into `main`.
- Integrate release-ready version updates from `dev` into `main` via pull requests after required CI workflows pass (`repo-ci`, plus `macos-ci` and/or `linux-ci` as triggered by changed paths).
- Each platform uses independent Semantic Versioning (`macos/VERSION`, `linux/VERSION`), platform changelogs (`macos/CHANGELOG.md`, `linux/CHANGELOG.md`), and platform tags:
  - Stable: `macos-vX.Y.Z`, `linux-vX.Y.Z`
  - Prerelease channels: `macos-vX.Y.Z-(alpha|beta|rc).N`, `linux-vX.Y.Z-(alpha|beta|rc).N`
- Use `python3 scripts/bump_version.py <macos|linux> <version>` to bump versions and keep manifests synced.

## Verification Commands
- Repo-wide checks:
  - `sh scripts/check_sensitive_data.sh`
  - `python3 scripts/check_versions.py --platform all --require-changelog`
  - `python3 scripts/validate_shared_fixtures.py`
  - `git diff --check`
- Platform quality gates:
  - macOS: `sh macos/scripts/check_quality.sh` (set `DESKTOP_COLLECTIONS_ALLOW_ADHOC=1` only when intentionally ad-hoc signing)
  - Linux: `bash linux/scripts/check_quality.sh`
