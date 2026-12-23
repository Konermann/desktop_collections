#!/bin/sh
# Release builds: puts the certificate from MACOS_CERTIFICATE (base64) and MACOS_CERTIFICATE_PASSWORD
# into a new keychain, makes that the only one in use, and prints the name of the certificate.
#
#   sh macos/scripts/import_signing_certificate.sh <new keychain>
set -eu

keychain="$1"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
umask 077

password=$(/usr/bin/openssl rand -hex 16)
printf '%s' "$MACOS_CERTIFICATE" | /usr/bin/base64 -D > "$work/certificate.p12"
{
  /usr/bin/security create-keychain -p "$password" "$keychain"
  /usr/bin/security set-keychain-settings -lut 21600 "$keychain"
  /usr/bin/security unlock-keychain -p "$password" "$keychain"
  /usr/bin/security import "$work/certificate.p12" -f pkcs12 -P "$MACOS_CERTIFICATE_PASSWORD" -A -k "$keychain"
  /usr/bin/security set-key-partition-list -S apple-tool:,apple: -k "$password" "$keychain"
  /usr/bin/security list-keychains -d user -s "$keychain"
} >&2

identity=$(/usr/bin/security find-identity -p codesigning "$keychain" | sed -n 's/.*"\(.*\)".*/\1/p' | head -n 1)
if [ -z "$identity" ]; then
  echo "error: MACOS_CERTIFICATE contains no certificate for code signing." >&2
  exit 1
fi
echo "$identity"
