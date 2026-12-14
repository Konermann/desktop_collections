#!/bin/sh
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
REPO_ROOT=$(CDPATH='' cd -- "$MACOS_DIR/.." && pwd)
cd "$REPO_ROOT"

echo "==> Checking AppDelegate ownership"
if git grep -n -E '^[[:space:]]*((private|fileprivate|internal|public|open)[[:space:]]+)?extension[[:space:]]+AppDelegate([^A-Za-z0-9_]|$)' -- 'macos/*.swift'; then
  echo "error: AppDelegate extensions remain; move behavior to an owning coordinator or controller." >&2
  exit 1
fi

echo "==> Checking Swift file sizes"
oversized_files=$(
  find macos -path "macos/build" -prune -o -name "*.swift" -print0 |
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
sh "$REPO_ROOT/scripts/check_sensitive_data.sh"

echo "==> Checking macOS version metadata"
python3 "$REPO_ROOT/scripts/check_versions.py" --platform macos

echo "==> Checking shell script syntax"
sh -n "$MACOS_DIR/build.sh"
sh -n "$MACOS_DIR/scripts/check_quality.sh"
sh -n "$MACOS_DIR/scripts/run_logic_tests.sh"
sh -n "$MACOS_DIR/scripts/check_release_bundle.sh"
sh -n "$MACOS_DIR/scripts/package_release.sh"
sh -n "$MACOS_DIR/scripts/benchmark_switcher.sh"
sh -n "$MACOS_DIR/scripts/generate_app_icon.sh"

echo "==> Running macOS logic tests"
sh "$MACOS_DIR/scripts/run_logic_tests.sh"

echo "==> Building macOS app"
"$MACOS_DIR/build.sh"

echo "==> Verifying macOS release bundle"
sh "$MACOS_DIR/scripts/check_release_bundle.sh"

echo "macOS quality checks passed."
