#!/bin/sh
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH='' cd -- "$MACOS_DIR/.." && pwd)
BUILD_DIR="${DESKTOP_COLLECTIONS_BUILD_DIR:-$MACOS_DIR/build}"
APP_DIR="$BUILD_DIR/Desktop Collections.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_BIN_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
MODULE_CACHE_DIR="$BUILD_DIR/ModuleCache"
VERSION_FILE="$MACOS_DIR/VERSION"
ENTITLEMENTS_FILE="$MACOS_DIR/Resources/DesktopCollections.entitlements"
ICON_FILE="$MACOS_DIR/Resources/DesktopCollections.icns"
STAGED_EXECUTABLE="$BUILD_DIR/.desktop-collections-executable.$$"
STAGED_INFO_PLIST="$BUILD_DIR/.desktop-collections-info.$$"
SOURCE_LIST="$BUILD_DIR/.desktop-collections-sources.$$"
DEFAULT_CODESIGN_IDENTITY="Desktop Collections Local Code Signing"
LOCAL_CODESIGN_IDENTITY_FILE="$MACOS_DIR/.desktop-collections-codesign-identity"
LEGACY_CODESIGN_IDENTITY_FILE="$REPO_ROOT/.desktop-collections-codesign-identity"

cleanup() {
  rm -f "$STAGED_EXECUTABLE" "$STAGED_INFO_PLIST" "$SOURCE_LIST"
}
trap cleanup EXIT HUP INT TERM

if [ ! -f "$VERSION_FILE" ]; then
  echo "error: missing version file: $VERSION_FILE" >&2
  exit 1
fi
app_version="${DESKTOP_COLLECTIONS_VERSION:-$(tr -d '[:space:]' < "$VERSION_FILE")}"

mkdir -p "$BUILD_DIR" "$MODULE_CACHE_DIR"

# Quoted, so the repository path may contain spaces.
find "$MACOS_DIR/Sources/DesktopCollections" -name '*.swift' | sort | sed 's/.*/"&"/' > "$SOURCE_LIST"

swiftc \
  -O \
  -whole-module-optimization \
  -num-threads "$(/usr/sbin/sysctl -n hw.ncpu)" \
  -target arm64-apple-macos13.0 \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework ServiceManagement \
  -framework SwiftUI \
  -o "$STAGED_EXECUTABLE" \
  "@$SOURCE_LIST"

cp "$MACOS_DIR/Resources/DesktopCollections-Info.plist" "$STAGED_INFO_PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $app_version" "$STAGED_INFO_PLIST"
if [ -n "${DESKTOP_COLLECTIONS_BUILD_NUMBER:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $DESKTOP_COLLECTIONS_BUILD_NUMBER" "$STAGED_INFO_PLIST"
fi
rm -rf "$APP_DIR"
mkdir -p "$MACOS_BIN_DIR" "$RESOURCES_DIR"
mv -f "$STAGED_EXECUTABLE" "$MACOS_BIN_DIR/Desktop Collections"
mv -f "$STAGED_INFO_PLIST" "$CONTENTS_DIR/Info.plist"
cp "$ICON_FILE" "$RESOURCES_DIR/DesktopCollections.icns"
cp "$REPO_ROOT/LICENSE" "$REPO_ROOT/THIRD_PARTY_NOTICES.md" "$RESOURCES_DIR/"
chmod +x "$MACOS_BIN_DIR/Desktop Collections"

# Signing identity: the environment variable, then the ignored local file, then the default name.
# Without a configured identity the build falls back to an ad-hoc signature.
codesign_identity="${DESKTOP_COLLECTIONS_CODESIGN_IDENTITY:-}"
for identity_file in "$LOCAL_CODESIGN_IDENTITY_FILE" "$LEGACY_CODESIGN_IDENTITY_FILE"; do
  if [ -z "$codesign_identity" ] && [ -f "$identity_file" ]; then
    codesign_identity=$(sed -n '1p' "$identity_file")
  fi
done
identity_is_configured=1
if [ -z "$codesign_identity" ]; then
  identity_is_configured=0
  codesign_identity="$DEFAULT_CODESIGN_IDENTITY"
fi

timestamp_option="--timestamp=none"
# A self-signed certificate does not have to be trusted for this, so -v is left out.
if /usr/bin/security find-identity -p codesigning 2>/dev/null | grep -F "\"$codesign_identity\"" >/dev/null 2>&1; then
  if [ "${DESKTOP_COLLECTIONS_CODESIGN_TIMESTAMP:-0}" = "1" ]; then
    timestamp_option="--timestamp"
  fi
elif [ "$identity_is_configured" = "1" ] && [ "${DESKTOP_COLLECTIONS_ALLOW_ADHOC:-0}" != "1" ]; then
  echo "error: code-signing identity \"$codesign_identity\" is unavailable." >&2
  echo "error: unlock the login keychain, or set DESKTOP_COLLECTIONS_ALLOW_ADHOC=1 to sign ad-hoc." >&2
  exit 1
else
  codesign_identity="-"
fi

/usr/bin/codesign \
  --force \
  --sign "$codesign_identity" \
  --options runtime \
  --entitlements "$ENTITLEMENTS_FILE" \
  "$timestamp_option" \
  "$APP_DIR"

if [ "$codesign_identity" = "-" ]; then
  echo "Signed Desktop Collections $app_version ad-hoc. macOS asks for Accessibility again after every" >&2
  echo "rebuild. To keep the permission, run once: sh macos/scripts/create_signing_certificate.sh" >&2
else
  echo "Signed Desktop Collections $app_version with \"$codesign_identity\"." >&2
fi

echo "$APP_DIR"
