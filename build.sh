#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/SpaceSets.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
MODULE_CACHE_DIR="$BUILD_DIR/ModuleCache"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$MODULE_CACHE_DIR"

swiftc \
  -O \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  -framework ApplicationServices \
  -o "$MACOS_DIR/SpaceSets" \
  "$ROOT_DIR/Sources/SpaceSets/main.swift"

swiftc \
  -O \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  -o "$RESOURCES_DIR/SpaceSetsLauncher" \
  "$ROOT_DIR/Sources/SpaceSetsLauncher/main.swift"

cp "$ROOT_DIR/Resources/SpaceSets-Info.plist" "$CONTENTS_DIR/Info.plist"
chmod +x "$MACOS_DIR/SpaceSets" "$RESOURCES_DIR/SpaceSetsLauncher"

/usr/bin/codesign --force --sign - "$RESOURCES_DIR/SpaceSetsLauncher" >/dev/null 2>&1 || true
/usr/bin/codesign --force --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "$APP_DIR"
