# Linux Claude Code Instructions (linux/CLAUDE.md)

Follow [`../AGENTS.md`](../AGENTS.md) and [`AGENTS.md`](AGENTS.md) when working in `linux/`.

## Essential Checks
- Build and test inside the rootless `desktop-collections-dev` Toolbx (or Fedora 45 container) using `--locked`.
- Keep Rust code formatted (`cargo fmt --manifest-path linux/Cargo.toml`) and warning-free (`cargo clippy`).
- Run `bash linux/scripts/check_quality.sh` and `bash linux/scripts/package_release.sh` before opening a PR.
- Keep GUI/KWin verification isolated in a disposable `kwin_wayland --virtual --no-lockscreen --xwayland` session with temporary XDG directories.
- Never introduce Qt/KF6/C++ dependencies or copyleft crates, and never silently steal KDE shortcuts or modify host MIME/autostart config outside explicit reversible `linux/setup.py` commands.
