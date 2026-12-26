# Working on this repository

Desktop Collections is an app switcher that groups apps and desktops by project. The macOS app and the Linux app are separate native programs. They share behavior, not code.

## Map

| Path | What it is |
| --- | --- |
| `macos/` | Swift app. Read [`macos/AGENTS.md`](macos/AGENTS.md) before you change it. |
| `linux/` | Rust app for KDE Plasma on Wayland. Read [`linux/AGENTS.md`](linux/AGENTS.md) before you change it. |
| `shared/specs/` | The rules both apps follow |
| `shared/fixtures/` | Test cases for these rules, run by the tests of both apps |
| `scripts/` | Checks and release tools |
| `install.sh` | The one-line installer |
| `benchmarks/results.json` | The only place with benchmark numbers |
| `docs/releasing.md` | How a release is made |

## Rules

- **Personal data:** never commit names, email addresses, home folders, credentials, certificates or real settings. Use invented examples.
- **Settings files:** people keep theirs across versions. Old files must stay readable, and a damaged file must never be overwritten without a copy.
- **Shared behavior:** if a change affects both apps, update `shared/specs/` and `shared/fixtures/` as well.
- **Changelog:** describe what users notice under `## [Unreleased]` in the changelog of the platform.
- **Generated files:** do not edit these by hand.
  - Benchmark table in `README.md`: `python3 scripts/update_benchmarks.py`
  - `docs/images/`: `sh macos/scripts/generate_screenshots.sh`
  - Version numbers: `python3 scripts/bump_version.py <macos|linux> <version>`
- **Git:** branch from `dev` and open a pull request into `dev`. Only releases go from `dev` to `main`. Never force-push or rewrite either branch, and never skip a failing check.

## Checks

Run the first line for every change, and the line of each platform you touched:

```sh
sh scripts/check_repository.sh
sh macos/scripts/check_quality.sh
bash linux/scripts/check_quality.sh
```
