#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP_DIR=${1:-"$ROOT_DIR/build/Desktop Collections.app"}
EXECUTABLE="$APP_DIR/Contents/MacOS/Desktop Collections"
INFO_PLIST="$APP_DIR/Contents/Info.plist"
ICON_FILE="$APP_DIR/Contents/Resources/DesktopCollections.icns"
ENTITLEMENTS=$(mktemp "${TMPDIR:-/tmp}/desktop-collections-entitlements.XXXXXX")

cleanup() {
  rm -f "$ENTITLEMENTS"
}
trap cleanup EXIT HUP INT TERM

test -x "$EXECUTABLE"
test -f "$INFO_PLIST"
test -f "$ICON_FILE"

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

/usr/bin/codesign --verify --deep --strict "$APP_DIR"
/usr/bin/codesign -d --entitlements :- "$APP_DIR" >"$ENTITLEMENTS" 2>/dev/null
apple_events=$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.automation.apple-events' "$ENTITLEMENTS")
if [ "$apple_events" != "true" ]; then
  echo "error: Apple Events entitlement is missing" >&2
  exit 1
fi

if ! /usr/bin/codesign -d --verbose=4 "$APP_DIR" 2>&1 | /usr/bin/grep -q 'flags=.*runtime'; then
  echo "error: hardened runtime is not enabled" >&2
  exit 1
fi

echo "Verified arm64 release bundle: $APP_DIR"
