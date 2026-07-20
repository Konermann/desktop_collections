#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR"

echo "==> Checking AppDelegate ownership"
if git grep -n -E '^[[:space:]]*((private|fileprivate|internal|public|open)[[:space:]]+)?extension[[:space:]]+AppDelegate([^A-Za-z0-9_]|$)' -- '*.swift'; then
  echo "error: AppDelegate extensions remain; move behavior to an owning coordinator or controller." >&2
  exit 1
fi

echo "==> Checking Swift file sizes"
oversized_files=$(
  find . -path "./build" -prune -o -path "./.git" -prune -o -name "*.swift" -print0 |
    xargs -0 wc -l |
    awk '$2 != "total" && $1 > 500 && $2 !~ /HammerspoonSpaces.swift$/ { print }'
)
if [ -n "$oversized_files" ]; then
  echo "error: Swift files above 500 lines:" >&2
  echo "$oversized_files" >&2
  exit 1
fi

echo "==> Checking diff whitespace"
git diff --check

echo "==> Checking tracked binary artifacts"
tracked_disk_images=$(git ls-files "*.dmg")
if [ -n "$tracked_disk_images" ]; then
  echo "error: disk images should not be tracked:" >&2
  echo "$tracked_disk_images" >&2
  echo "Move local installers outside the repo or remove them from git tracking." >&2
  exit 1
fi

echo "==> Checking tracked sensitive data"
sh scripts/check_sensitive_data.sh

echo "==> Running logic tests"
sh scripts/run_logic_tests.sh

echo "==> Building app"
./build.sh

echo "==> Verifying release bundle"
sh scripts/check_release_bundle.sh

echo "Quality checks passed."
