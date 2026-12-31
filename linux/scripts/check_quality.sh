#!/usr/bin/env bash
# Run all checks for the Linux app. They change nothing outside of build/.
set -euo pipefail

LINUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$LINUX_DIR/.." && pwd)"
PROGRAMS="${CARGO_TARGET_DIR:-$REPO_ROOT/build/gpui-target}/release"
FLAGS=(--manifest-path "$LINUX_DIR/Cargo.toml" --locked)
cd "$REPO_ROOT"

step() {
    printf '==> %s\n' "$1"
}

cargo() {
    "$LINUX_DIR/scripts/cargo.sh" "$@"
}

step "Repository checks"
git --no-pager diff --check
sh scripts/check_sensitive_data.sh
python3 scripts/check_versions.py --platform linux
python3 scripts/validate_shared_fixtures.py

step "Scripts"
for script in linux/rebuild.sh linux/scripts/*.sh; do
    bash -n "$script"
done
if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -S warning linux/rebuild.sh linux/scripts/*.sh
fi
python3 -B - linux/setup.py linux/scripts/*.py linux/tests/*.py <<'PYTHON'
import ast, pathlib, sys
for name in sys.argv[1:]:
    ast.parse(pathlib.Path(name).read_text(encoding="utf-8"), name)
PYTHON
python3 -B -m unittest discover -s linux/tests

step "Formatting"
cargo fmt --manifest-path "$LINUX_DIR/Cargo.toml" -- --check

step "Licenses"
cargo metadata "${FLAGS[@]}" --format-version 1 \
    --filter-platform "$(uname -m)-unknown-linux-gnu" | python3 linux/scripts/check_licenses.py

step "Lints"
if ! cargo clippy --version >/dev/null 2>&1; then
    echo "error: clippy is missing. On Fedora: dnf install clippy" >&2
    exit 1
fi
cargo clippy "${FLAGS[@]}" --all-targets -- -D warnings

step "Release build"
cargo build "${FLAGS[@]}" --release
# This version came out in early 2024, like Plasma 6.
OLDEST_GLIBC=2.39
for program in "$PROGRAMS/desktop-collections" "$PROGRAMS/installer"; do
    # It must start on a desktop without these libraries.
    if ldd "$program" | grep -E 'libQt|libKF6|libLayerShellQt|libstdc\+\+'; then
        echo "error: $program needs the libraries above." >&2
        exit 1
    fi
    if grep -qaF -e "$REPO_ROOT/" -e "$HOME/" "$program"; then
        echo "error: $program contains folders of this computer. linux/scripts/cargo.sh should replace them." >&2
        exit 1
    fi
    glibc="$(grep -aoE 'GLIBC_2\.[0-9]+' "$program" | cut -d _ -f 2 | sort -Vu | tail -n 1)"
    if [[ "$(printf '%s\n' "$glibc" "$OLDEST_GLIBC" | sort -V | tail -n 1)" != "$OLDEST_GLIBC" ]]; then
        echo "error: $program needs glibc $glibc, but it must start with $OLDEST_GLIBC." >&2
        echo "'objdump -T' shows which functions need it. linux/src/math.rs shows a way around them." >&2
        exit 1
    fi
done

step "Tests"
cargo test "${FLAGS[@]}" --release

echo "Linux quality checks passed."
