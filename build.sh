#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/SpaceSets.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
MODULE_CACHE_DIR="$BUILD_DIR/ModuleCache"
DEFAULT_CODESIGN_IDENTITY="SpaceSets Local Code Signing"
LOCAL_CODESIGN_IDENTITY_FILE="$ROOT_DIR/.spacesets-codesign-identity"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$MODULE_CACHE_DIR"

swift_sources=$(find "$ROOT_DIR/Sources/SpaceSets" -name "*.swift" -print | sort)

swiftc \
  -O \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework ServiceManagement \
  -framework SwiftUI \
  -o "$MACOS_DIR/SpaceSets" \
  $swift_sources

cp "$ROOT_DIR/Resources/SpaceSets-Info.plist" "$CONTENTS_DIR/Info.plist"
chmod +x "$MACOS_DIR/SpaceSets"

codesign_identity="${SPACESETS_CODESIGN_IDENTITY:-}"
if [ -z "$codesign_identity" ] && [ -f "$LOCAL_CODESIGN_IDENTITY_FILE" ]; then
  codesign_identity=$(sed -n '1p' "$LOCAL_CODESIGN_IDENTITY_FILE")
fi
if [ -z "$codesign_identity" ]; then
  codesign_identity="$DEFAULT_CODESIGN_IDENTITY"
fi

if /usr/bin/security find-identity -v -p codesigning 2>/dev/null | grep -F "\"$codesign_identity\"" >/dev/null 2>&1; then
  /usr/bin/codesign --force --sign "$codesign_identity" --timestamp=none "$APP_DIR"
  echo "Signed SpaceSets with \"$codesign_identity\"." >&2
else
  /usr/bin/codesign --force --sign - "$APP_DIR" >/dev/null 2>&1 || true
  echo "warning: signed SpaceSets ad-hoc. macOS may require Accessibility permission again after rebuilds." >&2
  echo "warning: create a local Code Signing certificate named \"$DEFAULT_CODESIGN_IDENTITY\" or set SPACESETS_CODESIGN_IDENTITY." >&2
fi

echo "$APP_DIR"
