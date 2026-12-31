# Linux app

Rust for KDE Plasma 6 on Wayland. One program contains everything: the switcher and the settings, drawn with GPUI, and the backend that talks to KWin and KDE.

[`docs/architecture.md`](docs/architecture.md) explains how the parts work together and how to try a change without touching your own desktop.

## Rules

- No Qt, KDE or C++ libraries. The program must start on a desktop without them.
- New dependencies need a permissive license, which `scripts/check_licenses.py` checks. The only LGPL files are the protocol descriptions from KDE in `protocols/`.
- `vendor/` holds changed copies of two GPUI crates. Keep the changes small, mark them in the code and list them in the README of the crate.
- Never take a shortcut or a link type away from another app unless the user agrees. Whatever `setup.py` changes, it can also undo.
- Try windows, shortcuts and links only in a separate KWin session with temporary folders. Run `setup.py` on a real desktop only when its user asks for it, and keep SELinux enforcing.
- Build with `--locked`, so that everyone gets the same versions of all crates.

## Commands

| Command | What it does |
| --- | --- |
| `bash linux/scripts/check_quality.sh` | Run everything CI runs: format, lints, licenses, build, tests |
| `bash linux/scripts/package_release.sh` | Pack the release archive and the installer |
| `./linux/rebuild.sh` | Build, install for the current user and restart |
| `cargo fmt --manifest-path linux/Cargo.toml` | Format the code |
| `python3 linux/scripts/benchmark.py` | Measure the switcher |

Fedora 45 is the reference system. On another one, build in a Toolbx container as described there.
