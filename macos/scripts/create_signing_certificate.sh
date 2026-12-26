#!/bin/sh
# Creates a free, self-signed certificate. With it, macOS recognizes every new build as the same app
# and keeps the Accessibility permission. Without it, each update has to be allowed again.
#
#   sh macos/scripts/create_signing_certificate.sh                  for builds on this Mac
#   sh macos/scripts/create_signing_certificate.sh release.p12      for GitHub releases (docs/releasing.md)
set -eu

release_file="${1:-}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM

name="Desktop Collections Local Code Signing"
if [ -n "$release_file" ]; then
  name="Desktop Collections"
  if [ -e "$release_file" ]; then
    echo "error: $release_file exists. Releases must keep their certificate, so it is not replaced." >&2
    exit 1
  fi
elif /usr/bin/security find-identity -p codesigning | grep -F "\"$name\"" >/dev/null; then
  echo "This Mac already has the certificate \"$name\"."
  exit 0
fi

cat > "$work/certificate.conf" <<CONFIGURATION
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = $name
[usage]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONFIGURATION

umask 077
password=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 7300 -config "$work/certificate.conf" \
  -keyout "$work/key.pem" -out "$work/certificate.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/certificate.pem" \
  -out "$work/certificate.p12" -passout "pass:$password"

if [ -z "$release_file" ]; then
  /usr/bin/security import "$work/certificate.p12" -f pkcs12 -P "$password" -T /usr/bin/codesign
  echo "Created \"$name\". macos/build.sh now uses it. macOS asks once whether codesign may use the key."
  exit 0
fi

mv "$work/certificate.p12" "$release_file"
cat <<NEXT
Created $release_file. Its password:

  $password

Store both in your password manager. Whoever has them can sign updates, and without them every user
has to allow the app again. Then give them to GitHub. The second command asks for the password.

  base64 -i "$release_file" | gh secret set MACOS_CERTIFICATE
  gh secret set MACOS_CERTIFICATE_PASSWORD

After that, delete $release_file here. Only GitHub and your password manager need it.
NEXT
