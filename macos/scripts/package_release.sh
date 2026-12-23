#!/bin/sh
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
artifact="Desktop-Collections-macos-${version}-arm64.zip"
archive_path="$OUT_DIR/$artifact"
rm -f "$archive_path" "$archive_path.sha256"

/usr/bin/ditto -c -k --keepParent "$APP_DIR" "$archive_path"
(
  cd "$OUT_DIR"
  /usr/bin/shasum -a 256 "$artifact" > "$artifact.sha256"
  /usr/bin/shasum -a 256 -c "$artifact.sha256"
)

echo "Packaged macOS release artifact: $archive_path"
