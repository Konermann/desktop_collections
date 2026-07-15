#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR"

sensitive_files=$(git ls-files \
  '.env' '*/.env' '.env.*' '*/.env.*' \
  'settings.json' '*/settings.json' \
  'usage-statistics.json' '*/usage-statistics.json' \
  'debug.log' '*/debug.log' '*.log' '*.sqlite' '*.sqlite3' '*.db' \
  '*.cer' '*.crt' '*.der' '*.key' '*.mobileprovision' '*.p12' '*.pem' '*.pfx' '*.provisionprofile')
if [ -n "$sensitive_files" ]; then
  echo "error: potentially private files are tracked:" >&2
  echo "$sensitive_files" >&2
  exit 1
fi

credential_pattern='-----BEGIN ([A-Z0-9 ]+ )?PRIVATE KEY-----|AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}|github_pat_[A-Za-z0-9_]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9_-]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{30,}|password[[:space:]]*[:=]|passwd[[:space:]]*[:=]|api[_-]?key[[:space:]]*[:=]|client[_-]?secret[[:space:]]*[:=]|access[_-]?token[[:space:]]*[:=]|auth[_-]?token[[:space:]]*[:=]'
credential_status=0
credential_files=$(git grep -I -l -E -e "$credential_pattern" -- .) || credential_status=$?
if [ "$credential_status" -gt 1 ]; then
  echo "error: tracked credential scan failed." >&2
  exit "$credential_status"
fi
if [ -n "$credential_files" ]; then
  echo "error: credential-shaped content appears in tracked files:" >&2
  echo "$credential_files" >&2
  exit 1
fi

mac_home_prefix='/''Users/'
unix_home_prefix='/''home/'
personal_data_pattern="${mac_home_prefix}[^/[:space:]]+/|${unix_home_prefix}[^/[:space:]]+/|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"
personal_data_status=0
personal_data_files=$(git grep -I -l -E -e "$personal_data_pattern" -- .) || personal_data_status=$?
if [ "$personal_data_status" -gt 1 ]; then
  echo "error: tracked personal-data scan failed." >&2
  exit "$personal_data_status"
fi
if [ -n "$personal_data_files" ]; then
  echo "error: personal paths or email addresses appear in tracked files:" >&2
  echo "$personal_data_files" >&2
  exit 1
fi

echo "Tracked sensitive-data check passed."
