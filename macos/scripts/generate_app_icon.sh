#!/bin/sh
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
SOURCE_FILE="$MACOS_DIR/scripts/AppIconGenerator.swift"
OUTPUT_FILE="$MACOS_DIR/Resources/DesktopCollections.icns"
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/desktop-collections-icon.XXXXXX")
MODULE_CACHE_DIR="$MACOS_DIR/build/IconModuleCache"

cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT HUP INT TERM

mkdir -p "$MODULE_CACHE_DIR"

swiftc \
  -target arm64-apple-macos13.0 \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  "$SOURCE_FILE" \
  -o "$WORK_DIR/generate-icon"

"$WORK_DIR/generate-icon" "$OUTPUT_FILE"
echo "$OUTPUT_FILE"
