#!/bin/sh
# Redraws every image of the README, the user guide and the disk image from the current code.
#
#   sh macos/scripts/generate_screenshots.sh            write docs/images and macos/Resources/DiskImage
#   sh macos/scripts/generate_screenshots.sh <folder>   write somewhere else, for example in CI
#
# The switcher in the images is the real one: this compiles the whole app, fills it with the invented
# setup in macos/Tools/Screenshots/DemoStory.swift and renders it offscreen. The desktop around it is
# drawn. The script needs no permissions and never reads your settings. App icons come from the apps
# installed on this Mac, with a built-in app as fallback. The animation needs img2webp
# (brew install webp) and is skipped without it.
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
OUTPUT_DIR="${1:-$MACOS_DIR/../docs/images}"
DISK_IMAGE_DIR="${1:-$MACOS_DIR/Resources}/DiskImage"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/desktop-collections-screenshots.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT HUP INT TERM

mkdir -p "$OUTPUT_DIR" "$DISK_IMAGE_DIR" "$WORK_DIR/images" "$WORK_DIR/frames" "$WORK_DIR/disk-image"
echo "Compiling the app with the demo setup..."
sh "$MACOS_DIR/scripts/compile_with_app.sh" \
    "$WORK_DIR/screenshots" "$MACOS_DIR/Tools/Screenshots" -j"$(/usr/sbin/sysctl -n hw.ncpu)"

echo "Drawing..."
"$WORK_DIR/screenshots" "$WORK_DIR/images" "$WORK_DIR/frames" "$WORK_DIR/disk-image" 2> "$WORK_DIR/log" || {
    cat "$WORK_DIR/log" >&2
    exit 1
}
grep '^warning:' "$WORK_DIR/log" >&2 || true

if command -v img2webp >/dev/null 2>&1; then
    (cd "$WORK_DIR/frames" && img2webp frames.txt >/dev/null)
    mv "$WORK_DIR/frames/demo.webp" "$WORK_DIR/images/"
else
    echo "warning: img2webp is missing, so demo.webp was not updated (brew install webp)" >&2
fi

cp "$WORK_DIR"/images/* "$OUTPUT_DIR/"
cp "$WORK_DIR"/disk-image/* "$DISK_IMAGE_DIR/"
echo "Updated $(find "$WORK_DIR/images" "$WORK_DIR/disk-image" -type f | wc -l | tr -d ' ') images in $OUTPUT_DIR and $DISK_IMAGE_DIR"
