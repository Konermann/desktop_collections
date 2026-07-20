#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP_DIR=${1:-"$ROOT_DIR/build/Desktop Collections.app"}
EXECUTABLE="$APP_DIR/Contents/MacOS/Desktop Collections"
INFO_PLIST="$APP_DIR/Contents/Info.plist"
ICON_FILE="$APP_DIR/Contents/Resources/DesktopCollections.icns"
ENTITLEMENTS=$(mktemp "${TMPDIR:-/tmp}/desktop-collections-entitlements.XXXXXX")
SIGNATURE_ERROR=$(mktemp "${TMPDIR:-/tmp}/desktop-collections-signature.XXXXXX")

cleanup() {
  rm -f "$ENTITLEMENTS" "$SIGNATURE_ERROR"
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

if ! /usr/bin/codesign --verify --deep --strict "$APP_DIR" 2>"$SIGNATURE_ERROR"; then
  if [ "${DESKTOP_COLLECTIONS_REQUIRE_TRUSTED_SIGNATURE:-0}" = "1" ] || \
      ! /usr/bin/grep -q 'CSSMERR_TP_NOT_TRUSTED' "$SIGNATURE_ERROR"; then
    /bin/cat "$SIGNATURE_ERROR" >&2
    exit 1
  fi
  echo "warning: local signing certificate is not in a trusted chain; bundle integrity checks continue." >&2
fi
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

echo "Verified arm64 release bundle: $APP_DIR"
