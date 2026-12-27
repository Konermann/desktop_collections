#!/usr/bin/env bash
# Pack the release build into dist/. The same commit always gives the same archive.
set -euo pipefail
umask 022

LINUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$LINUX_DIR/.." && pwd)"
BINARY="${CARGO_TARGET_DIR:-$REPO_ROOT/build/gpui-target}/release/desktop-collections"
OUT_DIR="${DC_DIST_DIR:-$REPO_ROOT/dist}"
ARCH="$(uname -m)"
VERSION="$(tr -d '[:space:]' < "$LINUX_DIR/VERSION")"

if [[ -n "${DESKTOP_COLLECTIONS_VERSION:-}" && "$DESKTOP_COLLECTIONS_VERSION" != "$VERSION" ]]; then
    echo "error: DESKTOP_COLLECTIONS_VERSION is $DESKTOP_COLLECTIONS_VERSION, but linux/VERSION is $VERSION" >&2
    exit 1
fi
if [[ ! -x "$BINARY" ]]; then
    echo "error: build the program first. $BINARY is missing." >&2
    exit 1
fi
if [[ "$("$BINARY" --version)" != "desktop-collections $VERSION" ]]; then
    echo "error: $BINARY is not version $VERSION." >&2
    exit 1
fi

NAME="desktop-collections-linux-$VERSION-$ARCH"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
STAGE="$WORK_DIR/$NAME"
mkdir -p "$STAGE/bin" "$STAGE/licenses" "$OUT_DIR"

install -m 0755 "$BINARY" "$STAGE/bin/desktop-collections"
install -m 0755 "$LINUX_DIR/setup.py" "$STAGE/bin/desktop-collections-setup"
install -m 0644 "$REPO_ROOT/shared/assets/icon.svg" "$STAGE/desktop-collections.svg"
install -m 0644 "$REPO_ROOT/LICENSE" "$REPO_ROOT/THIRD_PARTY_NOTICES.md" "$LINUX_DIR/CHANGELOG.md" "$STAGE"
install -m 0644 "$LINUX_DIR/protocols/"*.txt "$LINUX_DIR/assets/fonts/OFL-1.1.txt" "$STAGE/licenses"
install -m 0644 "$LINUX_DIR/vendor/gpui_platform_linux/LICENSE-APACHE" "$STAGE/licenses/Apache-2.0.txt"
"$LINUX_DIR/scripts/cargo.sh" metadata --manifest-path "$LINUX_DIR/Cargo.toml" --locked \
    --format-version 1 --filter-platform "$ARCH-unknown-linux-gnu" \
    | python3 "$LINUX_DIR/scripts/check_licenses.py" --output "$STAGE/licenses/rust-crates.txt"

cat > "$STAGE/install.sh" <<'INSTALL'
#!/bin/sh
# Install or upgrade Desktop Collections for the current user, and start it.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
exec python3 -I "$here/bin/desktop-collections-setup" install "$here/bin/desktop-collections" --restart "$@"
INSTALL
chmod 0755 "$STAGE/install.sh"

cat > "$STAGE/README.txt" <<README
Desktop Collections $VERSION for KDE Plasma on Wayland ($ARCH)

Install or upgrade:  ./install.sh
Remove:              ~/.local/bin/desktop-collections-setup uninstall

The program goes to ~/.local/bin. Your settings are in ~/.config/desktop-collections and stay there
when you remove it.
README

EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$REPO_ROOT" log -1 --format=%ct 2>/dev/null || date +%s)}"
tar --sort=name --mtime="@$EPOCH" --owner=0 --group=0 --numeric-owner \
    -C "$WORK_DIR" -cf - "$NAME" | gzip -n -9 > "$OUT_DIR/$NAME.tar.gz"
(cd "$OUT_DIR" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256")

echo "Packed $OUT_DIR/$NAME.tar.gz"
