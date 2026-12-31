#!/usr/bin/env bash
# Pack the release build into dist/: an archive, and an installer that opens with a double-click.
# The same commit always gives the same files.
set -euo pipefail
umask 022

LINUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$LINUX_DIR/.." && pwd)"
PROGRAMS="${CARGO_TARGET_DIR:-$REPO_ROOT/build/gpui-target}/release"
BINARY="$PROGRAMS/desktop-collections"
INSTALLER="$PROGRAMS/installer"
OUT_DIR="${DC_DIST_DIR:-$REPO_ROOT/dist}"
ARCH="$(uname -m)"
VERSION="$(tr -d '[:space:]' < "$LINUX_DIR/VERSION")"

if [[ -n "${DESKTOP_COLLECTIONS_VERSION:-}" && "$DESKTOP_COLLECTIONS_VERSION" != "$VERSION" ]]; then
    echo "error: DESKTOP_COLLECTIONS_VERSION is $DESKTOP_COLLECTIONS_VERSION, but linux/VERSION is $VERSION" >&2
    exit 1
fi
for program in "$BINARY" "$INSTALLER"; do
    if [[ ! -x "$program" ]]; then
        echo "error: build the program first. $program is missing." >&2
        exit 1
    fi
done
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
install -m 0755 "$LINUX_DIR/scripts/install_package.sh" "$STAGE/install.sh"
install -m 0644 "$REPO_ROOT/shared/assets/icon.svg" "$STAGE/desktop-collections.svg"
install -m 0644 "$REPO_ROOT/LICENSE" "$REPO_ROOT/THIRD_PARTY_NOTICES.md" "$LINUX_DIR/CHANGELOG.md" "$STAGE"
install -m 0644 "$LINUX_DIR/protocols/"*.txt "$LINUX_DIR/assets/fonts/OFL-1.1.txt" "$STAGE/licenses"
install -m 0644 "$LINUX_DIR/vendor/gpui_platform_linux/LICENSE-APACHE" "$STAGE/licenses/Apache-2.0.txt"
"$LINUX_DIR/scripts/cargo.sh" metadata --manifest-path "$LINUX_DIR/Cargo.toml" --locked \
    --format-version 1 --filter-platform "$ARCH-unknown-linux-gnu" \
    | python3 "$LINUX_DIR/scripts/check_licenses.py" --output "$STAGE/licenses/rust-crates.txt"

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
# linux/src/bin/installer.rs finds the archive behind itself with the size at the end.
{
    cat "$INSTALLER" "$OUT_DIR/$NAME.tar.gz"
    printf 'archive=%016d' "$(stat --format %s "$OUT_DIR/$NAME.tar.gz")"
} > "$OUT_DIR/$NAME.run"
chmod 0755 "$OUT_DIR/$NAME.run"

for file in "$NAME.tar.gz" "$NAME.run"; do
    (cd "$OUT_DIR" && sha256sum "$file" > "$file.sha256")
    echo "Packed $OUT_DIR/$file"
done
