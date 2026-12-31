#!/bin/sh
# Packs the built app into dist/: a disk image for people, and a ZIP file for the installer, updates and Homebrew.
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
REPO_ROOT=$(CDPATH='' cd -- "$MACOS_DIR/.." && pwd)
APP_DIR=${1:-"${DESKTOP_COLLECTIONS_BUILD_DIR:-$MACOS_DIR/build}/Desktop Collections.app"}
OUT_DIR=${DC_DIST_DIR:-"$REPO_ROOT/dist"}
VERSION_FILE="$MACOS_DIR/VERSION"

if [ ! -f "$VERSION_FILE" ]; then
  echo "error: missing version file: $VERSION_FILE" >&2
  exit 1
fi

version=$(tr -d '[:space:]' < "$VERSION_FILE")
if [ -n "${DESKTOP_COLLECTIONS_VERSION:-}" ] && [ "$DESKTOP_COLLECTIONS_VERSION" != "$version" ]; then
  echo "error: DESKTOP_COLLECTIONS_VERSION ($DESKTOP_COLLECTIONS_VERSION) != macos/VERSION ($version)" >&2
  exit 1
fi

executable="$APP_DIR/Contents/MacOS/Desktop Collections"
if [ ! -x "$executable" ]; then
  echo "error: missing built executable: $executable" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
name="Desktop-Collections-macos-${version}-arm64"
rm -f "$OUT_DIR/$name".*

/usr/bin/ditto -c -k --keepParent "$APP_DIR" "$OUT_DIR/$name.zip"
sh "$MACOS_DIR/scripts/create_disk_image.sh" "$APP_DIR" "$OUT_DIR/$name.dmg"

cd "$OUT_DIR"
for file in "$name.zip" "$name.dmg"; do
  /usr/bin/shasum -a 256 "$file" > "$file.sha256"
  /usr/bin/shasum -a 256 -c "$file.sha256"
done
