#!/bin/sh
# Opens real links, web pages and apps with the app's own code and checks what arrives in test apps.
#
# Your browser, your settings and your link handlers are not touched. The test apps appear in the Dock
# and take the focus for about half a minute.
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/desktop-collections-links.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT HUP INT TERM

swiftc -framework AppKit -o "$WORK_DIR/TestApp" "$MACOS_DIR/Tests/TestApp/main.swift" &
test_app=$!
sh "$MACOS_DIR/scripts/compile_with_app.sh" \
  "$WORK_DIR/LinkTests" "$MACOS_DIR/Tests/DesktopCollectionsLinkTests" \
  -j"$(/usr/sbin/sysctl -n hw.ncpu)"
wait "$test_app"

"$WORK_DIR/LinkTests" "$WORK_DIR/TestApp" "$WORK_DIR"
