#!/bin/sh
# Every check that is not about one platform. CI runs the same script.
set -eu

ROOT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT_DIR"

echo "==> Whitespace and disk images"
# Compared with an empty tree, so every tracked line is checked.
git diff --check "$(git hash-object -t tree /dev/null)"
if git ls-files '*.dmg' | grep .; then
  echo "error: disk images belong to a release, not into the repository." >&2
  exit 1
fi

echo "==> Private files and personal data"
sh scripts/check_sensitive_data.sh

echo "==> Versions, changelogs and release notes"
python3 scripts/check_versions.py --platform all --require-changelog
for platform in macos linux; do
  version=$(tr -d '[:space:]' < "$platform/VERSION")
  python3 scripts/extract_release_notes.py --platform "$platform" --tag "$platform-v$version" --name example > /dev/null
done

echo "==> Shared test cases"
python3 scripts/validate_shared_fixtures.py

echo "==> Documents"
python3 scripts/check_links.py
python3 scripts/update_benchmarks.py --check

echo "==> Python and shell scripts"
git ls-files -z '*.py' | xargs -0 python3 -m py_compile
if command -v shellcheck > /dev/null; then
  git ls-files -z '*.sh' | xargs -0 shellcheck -S warning
else
  echo "shellcheck is not installed, so only the syntax is checked." >&2
  git ls-files -z '*.sh' | xargs -0 -n 1 sh -n
fi

echo "==> One-line installer"
python3 scripts/test_installer.py

echo "Repository checks passed."
