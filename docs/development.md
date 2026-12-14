# Development and Testing Guide

This guide covers day-to-day development, local testing, and quality checks across the Desktop Collections monorepo.

## Branching & Pull Requests
1. Sync `dev` and work on the platform-scoped development branch (`dev-mac-gemini` for macOS, `dev-linux-gemini` for Linux/KDE):
   ```sh
   git checkout dev
   git pull --ff-only origin dev
   git checkout dev-mac-gemini   # or dev-linux-gemini for Linux/KDE
   git merge --ff-only dev
   ```
2. Keep commits focused and avoid unrelated functional changes.
3. Run the repo-wide checks and the quality gate for each affected platform before integrating into `dev`.
4. After finishing a change on `dev-mac-gemini` or `dev-linux-gemini`, merge it into `dev` once CI/quality checks pass.
5. Merge `dev` into `main` only for complete, versioned releases (`VERSION` + `CHANGELOG.md` finalized).

## Repository-Wide Checks
Run from the repository root:

```sh
sh scripts/check_sensitive_data.sh
python3 scripts/check_versions.py --platform all --require-changelog
python3 scripts/validate_shared_fixtures.py
git diff --check
```

`Repository CI` (`.github/workflows/repo-ci.yml`) runs these checks plus `py_compile`, `sh -n`/`bash -n`, `shellcheck`, and release-notes extraction on every PR and push to `main` or `dev`.

## macOS Development (`macos/`)
Requirements: Apple Silicon Mac, macOS 13+, Apple Command Line Tools, and a local signing identity (`Desktop Collections Local Code Signing`) or explicit `DESKTOP_COLLECTIONS_ALLOW_ADHOC=1`.

```sh
# Fast logic test suite
sh macos/scripts/run_logic_tests.sh

# Build macos/build/Desktop Collections.app
./macos/build.sh

# Full local macOS quality gate (architecture rules, 500-line check, tests, build, bundle check)
sh macos/scripts/check_quality.sh
```

See [`macos/docs/installation.md`](../macos/docs/installation.md) and [`macos/docs/code-quality.md`](../macos/docs/code-quality.md) for local signing setup and Swift code-quality rules.

## Linux Development (`linux/`)
Requirements: Fedora 45 (or compatible KDE Plasma 6 Wayland environment) with a rootless `desktop-collections-dev` Toolbx (or matching Fedora container) containing Rust/Cargo, `gcc`, `pkgconf-pkg-config`, `wayland-devel`, `fontconfig-devel`, `vulkan-loader-devel`, `libxkbcommon-devel`, and `libxcb-devel` (zero Qt, KF6, C++, or CMake dependencies).

```sh
# Full Linux quality gate (formatting, clippy, license audit, Cargo release build, ldd check, Cargo tests, security & version checks)
bash linux/scripts/check_quality.sh

# Format Rust sources
cargo fmt --manifest-path linux/Cargo.toml

# Build reproducible versioned Linux release tarball + SHA-256 checksum
bash linux/scripts/package_release.sh

# Local Toolbx rebuild, unit test, install, and automatic restart on the workstation
./linux/rebuild.sh
./linux/rebuild.sh --settings
```

Routine GUI verification on Linux should run in a disposable `kwin_wayland --virtual --no-lockscreen --xwayland` session with temporary `XDG_*` directories and a private session D-Bus so production shortcuts, MIME handlers, and desktop settings remain untouched.

See [`linux/docs/linux.md`](../linux/docs/linux.md) for full Linux architecture, setup, parity, and benchmark details.

## Shared Specifications & Fixtures (`shared/`)
When changing cross-platform user-facing behavior (such as search ranking, link sanitization, or collection/activity semantics):
1. Update the relevant specification in [`shared/specs/`](../shared/specs/).
2. Update or add test vectors in [`shared/fixtures/`](../shared/fixtures/) and verify with `python3 scripts/validate_shared_fixtures.py`.
3. Ensure both platforms' tests reflect the updated behavior.
