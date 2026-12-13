#!/usr/bin/env bash
set -euo pipefail

LINUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$LINUX_DIR/.." && pwd)"
BUILD_CMAKE="${DC_CMAKE_BUILD_DIR:-$REPO_ROOT/build/linux-gpui-platform}"
CARGO_TARGET="${CARGO_TARGET_DIR:-$REPO_ROOT/build/gpui-target}"
OUT_DIR="${DC_DIST_DIR:-$REPO_ROOT/dist}"
ARCH="$(uname -m)"

VERSION="$(tr -d '[:space:]' < "$LINUX_DIR/VERSION")"
if [[ -n "${DESKTOP_COLLECTIONS_VERSION:-}" && "$DESKTOP_COLLECTIONS_VERSION" != "$VERSION" ]]; then
    echo "error: DESKTOP_COLLECTIONS_VERSION ($DESKTOP_COLLECTIONS_VERSION) != linux/VERSION ($VERSION)" >&2
    exit 1
fi

FRONTEND_BIN="$CARGO_TARGET/release/desktop-collections-gpui"
COMPANION_BIN="$BUILD_CMAKE/desktop-collections"
for binary in "$FRONTEND_BIN" "$COMPANION_BIN"; do
    if [[ ! -x "$binary" ]]; then
        echo "error: missing built executable: $binary" >&2
        exit 1
    fi
done

STAGE_NAME="desktop-collections-linux-${VERSION}-${ARCH}"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/dc-linux-pkg.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
STAGE_DIR="$WORK_DIR/$STAGE_NAME"

mkdir -p "$STAGE_DIR/bin" "$OUT_DIR"
install -m 0755 "$FRONTEND_BIN" "$STAGE_DIR/bin/desktop-collections-gpui"
install -m 0755 "$COMPANION_BIN" "$STAGE_DIR/bin/desktop-collections-platform"
install -m 0755 "$LINUX_DIR/setup.py" "$STAGE_DIR/bin/desktop-collections-setup"
install -m 0644 "$REPO_ROOT/LICENSE" "$STAGE_DIR/LICENSE"
install -m 0644 "$REPO_ROOT/THIRD_PARTY_NOTICES.md" "$STAGE_DIR/THIRD_PARTY_NOTICES.md"
install -m 0644 "$LINUX_DIR/CHANGELOG.md" "$STAGE_DIR/CHANGELOG.md"
install -m 0644 "$REPO_ROOT/shared/assets/icon.svg" "$STAGE_DIR/desktop-collections.svg"

cat > "$STAGE_DIR/install.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$HERE/bin/desktop-collections-setup" install-gpui \
    "$HERE/bin/desktop-collections-gpui" \
    "$HERE/bin/desktop-collections-platform" \
    --restart "$@"
EOF
chmod 0755 "$STAGE_DIR/install.sh"

cat > "$STAGE_DIR/README.txt" <<EOF
Desktop Collections for Linux (KDE Plasma Wayland) ${VERSION} (${ARCH})

Install or upgrade for the current user:
  ./install.sh

Install and open Settings immediately:
  ./install.sh --settings

Switch to the saved Qt fallback UI:
  python3 ./bin/desktop-collections-setup frontend qt

Uninstall (keeps local settings in ~/.config/desktop-collections):
  python3 ./bin/desktop-collections-setup uninstall
EOF

SOURCE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$REPO_ROOT" log -1 --format=%ct 2>/dev/null || date +%s)}"
ARCHIVE_PATH="$OUT_DIR/${STAGE_NAME}.tar.gz"

tar \
    --sort=name \
    --mtime="@${SOURCE_EPOCH}" \
    --owner=0 \
    --group=0 \
    --numeric-owner \
    -C "$WORK_DIR" \
    -cf - "$STAGE_NAME" | gzip -n -9 > "$ARCHIVE_PATH"

(
    cd "$OUT_DIR"
    sha256sum "${STAGE_NAME}.tar.gz" > "${STAGE_NAME}.tar.gz.sha256"
    sha256sum -c "${STAGE_NAME}.tar.gz.sha256"
)

echo "Packaged Linux release artifact: $ARCHIVE_PATH"
