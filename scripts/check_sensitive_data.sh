#!/bin/sh
# Fails when a tracked file looks private: local settings, keys, credentials, home folders or email addresses.
set -eu

ROOT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR"

private_files=$(git ls-files \
  '.env' '*/.env' '.env.*' '*/.env.*' \
  'settings.json*' '*/settings.json*' 'settings.invalid*' '*/settings.invalid*' \
  'usage.json*' '*/usage.json*' 'usage-statistics*.json*' '*/usage-statistics*.json*' \
  'links-state.json*' '*/links-state.json*' \
  '*.log' '*.sqlite' '*.sqlite3' '*.db' \
  '*.cer' '*.crt' '*.der' '*.key' '*.mobileprovision' '*.p12' '*.pem' '*.pfx' '*.provisionprofile' \
  '*.asc' '*.sig')
if [ -n "$private_files" ]; then
  echo "error: files that may be private are tracked:" >&2
  echo "$private_files" >&2
  exit 1
fi

# Fails with a list of files if one of them matches. The matching text itself is never printed.
reject() {
  description=$1
  shift
  status=0
  files=$(git grep -I -l "$@" -- .) || status=$?
  if [ "$status" -gt 1 ]; then
    echo "error: could not search for $description." >&2
    exit "$status"
  fi
  if [ -n "$files" ]; then
    echo "error: $description found in:" >&2
    echo "$files" >&2
    exit 1
  fi
}

reject "a key or token" -E -e '-----BEGIN ([A-Z0-9 ]+ )?PRIVATE KEY-----|(AKIA|ASIA)[0-9A-Z]{16}|github_pat_[A-Za-z0-9_]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|glpat-[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9_-]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{30,}'

names='(password|passwd|api[_-]?key|client[_-]?secret|access[_-]?token|auth[_-]?token)'
quote="[\"']"
reject "a password or token value" -i -E \
  -e "$names${quote}?[[:space:]]*[:=][[:space:]]*${quote}[^\"'\$]{4,}$quote" \
  -e "^[[:space:]]*(export[[:space:]]+)?[A-Z0-9_-]*${names}[[:space:]]*[:=][[:space:]]*[A-Z0-9+/_.=-]{8,}[[:space:]]*\$"

# Split so that this file does not match itself.
reject "a home folder or email address" -E \
  -e '/''Users/[A-Za-z0-9._-]+|/''home/[A-Za-z0-9._-]+' \
  -e '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'

echo "No private data found in tracked files."
