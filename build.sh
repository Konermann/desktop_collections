#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/Desktop Collections.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
MODULE_CACHE_DIR="$BUILD_DIR/ModuleCache"
ENTITLEMENTS_FILE="$ROOT_DIR/Resources/DesktopCollections.entitlements"
ICON_FILE="$ROOT_DIR/Resources/DesktopCollections.icns"
STAGED_EXECUTABLE="$BUILD_DIR/.desktop-collections-executable.$$"
STAGED_INFO_PLIST="$BUILD_DIR/.desktop-collections-info.$$"
DEFAULT_CODESIGN_IDENTITY="Desktop Collections Local Code Signing"
LOCAL_CODESIGN_IDENTITY_FILE="$ROOT_DIR/.desktop-collections-codesign-identity"

cleanup() {
  rm -f "$STAGED_EXECUTABLE" "$STAGED_INFO_PLIST"
}
trap cleanup EXIT HUP INT TERM

rm -rf "$APP_DIR"
mkdir -p "$BUILD_DIR" "$MODULE_CACHE_DIR"

swift_sources=$(find "$ROOT_DIR/Sources/DesktopCollections" -name "*.swift" -print | sort)

swiftc \
  -O \
  -target arm64-apple-macos13.0 \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework ServiceManagement \
  -framework SwiftUI \
  -o "$STAGED_EXECUTABLE" \
  $swift_sources

cp "$ROOT_DIR/Resources/DesktopCollections-Info.plist" "$STAGED_INFO_PLIST"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
mv -f "$STAGED_EXECUTABLE" "$MACOS_DIR/Desktop Collections"
mv -f "$STAGED_INFO_PLIST" "$CONTENTS_DIR/Info.plist"
cp "$ICON_FILE" "$RESOURCES_DIR/DesktopCollections.icns"
chmod +x "$MACOS_DIR/Desktop Collections"

codesign_identity="${DESKTOP_COLLECTIONS_CODESIGN_IDENTITY:-}"
if [ -z "$codesign_identity" ] && [ -f "$LOCAL_CODESIGN_IDENTITY_FILE" ]; then
  codesign_identity=$(sed -n '1p' "$LOCAL_CODESIGN_IDENTITY_FILE")
fi
if [ -z "$codesign_identity" ]; then
  codesign_identity="$DEFAULT_CODESIGN_IDENTITY"
fi
if /usr/bin/security find-identity -v -p codesigning 2>/dev/null | grep -F "\"$codesign_identity\"" >/dev/null 2>&1; then
  timestamp_option="--timestamp=none"
  if [ "${DESKTOP_COLLECTIONS_CODESIGN_TIMESTAMP:-0}" = "1" ]; then
    timestamp_option="--timestamp"
  fi
  /usr/bin/codesign \
    --force \
    --sign "$codesign_identity" \
    --options runtime \
    --entitlements "$ENTITLEMENTS_FILE" \
    "$timestamp_option" \
    "$APP_DIR"

  echo "Signed Desktop Collections with \"$codesign_identity\"." >&2

elif [ "${DESKTOP_COLLECTIONS_ALLOW_ADHOC:-0}" = "1" ]; then
  /usr/bin/codesign \
    --force \
    --sign - \
    --options runtime \
    --entitlements "$ENTITLEMENTS_FILE" \
    --timestamp=none \
    "$APP_DIR"

  echo "warning: signed Desktop Collections ad-hoc because DESKTOP_COLLECTIONS_ALLOW_ADHOC=1." >&2

else
  echo "error: code-signing identity \"$codesign_identity\" is unavailable." >&2
  echo "error: when using Codex, run ./build.sh outside the sandbox so it can access the login Keychain." >&2
  echo "error: set DESKTOP_COLLECTIONS_ALLOW_ADHOC=1 only when ad-hoc signing is intentional." >&2
  exit 1
fi

echo "$APP_DIR"
