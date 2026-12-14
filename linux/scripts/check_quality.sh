#!/usr/bin/env bash
set -euo pipefail

LINUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$LINUX_DIR/.." && pwd)"
CARGO_TARGET="${CARGO_TARGET_DIR:-$REPO_ROOT/build/gpui-target}"
CARGO_HOME_DIR="${CARGO_HOME:-}"
CONTAINER="${DC_TOOLBOX:-desktop-collections-dev}"
USE_TOOLBOX=0

if [[ -z "$CARGO_HOME_DIR" && -d "$REPO_ROOT/build/gpui-cargo" ]]; then
    CARGO_HOME_DIR="$REPO_ROOT/build/gpui-cargo"
fi

if ! command -v cargo >/dev/null 2>&1; then
    if command -v toolbox >/dev/null 2>&1; then
        USE_TOOLBOX=1
    else
        echo "error: cargo is required (or run inside the Fedora dev container/Toolbx)." >&2
        exit 1
    fi
fi

run_in_env() {
    if [[ "$USE_TOOLBOX" -eq 1 ]]; then
        toolbox run --container "$CONTAINER" "$@"
    else
        "$@"
    fi
}

cd "$REPO_ROOT"

echo "==> Checking diff whitespace"
git --no-pager diff --check

echo "==> Checking tracked sensitive data"
sh "$REPO_ROOT/scripts/check_sensitive_data.sh"

echo "==> Checking Linux version metadata"
python3 "$REPO_ROOT/scripts/check_versions.py" --platform linux

echo "==> Validating shared fixtures and assets"
python3 "$REPO_ROOT/scripts/validate_shared_fixtures.py"

echo "==> Checking Python and shell script syntax"
python3 -m py_compile \
    "$LINUX_DIR/setup.py" \
    "$LINUX_DIR/scripts/check_licenses.py" \
    "$REPO_ROOT/scripts/check_versions.py" \
    "$REPO_ROOT/scripts/bump_version.py" \
    "$REPO_ROOT/scripts/extract_release_notes.py" \
    "$REPO_ROOT/scripts/validate_shared_fixtures.py"
bash -n "$LINUX_DIR/rebuild.sh"
bash -n "$LINUX_DIR/scripts/check_quality.sh"
bash -n "$LINUX_DIR/scripts/package_release.sh"
if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -S warning \
        "$LINUX_DIR/rebuild.sh" \
        "$LINUX_DIR/scripts/check_quality.sh" \
        "$LINUX_DIR/scripts/package_release.sh"
fi

CARGO_ENV=("CARGO_TARGET_DIR=$CARGO_TARGET")
CARGO_FLAGS=(--manifest-path "$LINUX_DIR/Cargo.toml" --locked)
if [[ -n "$CARGO_HOME_DIR" ]]; then
    CARGO_ENV+=("CARGO_HOME=$CARGO_HOME_DIR")
    if [[ "${DC_CARGO_OFFLINE:-1}" == "1" ]]; then
        CARGO_FLAGS+=(--offline)
    fi
fi

echo "==> Checking Rust formatting"
run_in_env env "${CARGO_ENV[@]}" cargo fmt --manifest-path "$LINUX_DIR/Cargo.toml" -- --check

echo "==> Checking Rust crate licenses"
run_in_env env "${CARGO_ENV[@]}" cargo metadata "${CARGO_FLAGS[@]}" \
    --filter-platform "$(uname -m)-unknown-linux-gnu" --format-version 1 \
    | python3 "$LINUX_DIR/scripts/check_licenses.py"

if run_in_env cargo clippy --version >/dev/null 2>&1; then
    echo "==> Running cargo clippy"
    run_in_env env "${CARGO_ENV[@]}" cargo clippy "${CARGO_FLAGS[@]}" --all-targets -- -D warnings
fi

echo "==> Building Desktop Collections (release)"
run_in_env env "${CARGO_ENV[@]}" cargo build "${CARGO_FLAGS[@]}" --release

echo "==> Verifying zero Qt/KF6/C++ runtime library dependencies"
BINARY="$CARGO_TARGET/release/desktop-collections"
if command -v ldd >/dev/null 2>&1; then
    LDD_OUT="$(ldd "$BINARY")"
    if grep -qE 'libQt|libKF6|libLayerShellQt|libstdc\+\+' <<< "$LDD_OUT"; then
        echo "error: unexpected Qt/KF6/C++ dynamic library linked into $BINARY:" >&2
        printf '%s\n' "$LDD_OUT" >&2
        exit 1
    fi
fi

echo "==> Running Rust unit and shared-fixture tests"
run_in_env env "${CARGO_ENV[@]}" cargo test "${CARGO_FLAGS[@]}" --release

echo "Linux quality checks passed."
