#!/bin/sh
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
APP_DIR=${1:-"${DESKTOP_COLLECTIONS_BUILD_DIR:-$MACOS_DIR/build}/Desktop Collections.app"}
EXECUTABLE="$APP_DIR/Contents/MacOS/Desktop Collections"
INFO_PLIST="$APP_DIR/Contents/Info.plist"
ICON_FILE="$APP_DIR/Contents/Resources/DesktopCollections.icns"
VERSION_FILE="$MACOS_DIR/VERSION"
ENTITLEMENTS=$(mktemp "${TMPDIR:-/tmp}/desktop-collections-entitlements.XXXXXX")

cleanup() {
  rm -f "$ENTITLEMENTS"
}
trap cleanup EXIT HUP INT TERM

test -x "$EXECUTABLE"
test -f "$INFO_PLIST"
test -f "$ICON_FILE"
for notice in LICENSE THIRD_PARTY_NOTICES.md; do
  if [ ! -s "$APP_DIR/Contents/Resources/$notice" ]; then
    echo "error: the bundle must contain $notice" >&2
    exit 1
  fi
done

architecture=$(/usr/bin/lipo -archs "$EXECUTABLE")
if [ "$architecture" != "arm64" ]; then
  echo "error: expected an arm64-only executable, found: $architecture" >&2
  exit 1
fi

bundle_identifier=$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$INFO_PLIST")
if [ "$bundle_identifier" != "io.github.konermann.desktopcollections" ]; then
  echo "error: unexpected bundle identifier: $bundle_identifier" >&2
  exit 1
fi

expected_version="${DESKTOP_COLLECTIONS_VERSION:-$(tr -d '[:space:]' < "$VERSION_FILE")}"
bundle_version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$INFO_PLIST")
if [ "$bundle_version" != "$expected_version" ]; then
  echo "error: bundle version $bundle_version does not match expected $expected_version" >&2
  exit 1
fi

/usr/bin/codesign --verify --deep --strict "$APP_DIR"
/usr/bin/codesign -d --entitlements "$ENTITLEMENTS" "$APP_DIR" 2>/dev/null
if ! /usr/bin/grep -q 'com.apple.security.automation.apple-events' "$ENTITLEMENTS" || \
    ! /usr/bin/grep -E -q '<true/>|\[Bool\][[:space:]]+true' "$ENTITLEMENTS"; then
  echo "error: Apple Events entitlement is missing" >&2
  exit 1
fi

if ! /usr/bin/codesign -d --verbose=4 "$APP_DIR" 2>&1 | /usr/bin/grep -q 'flags=.*runtime'; then
  echo "error: hardened runtime is not enabled" >&2
  exit 1
fi

echo "Verified arm64 release bundle ($bundle_version): $APP_DIR"
