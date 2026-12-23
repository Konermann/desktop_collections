#!/usr/bin/env bash
# Run cargo on this system, or in the development container if cargo is not installed here.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [[ -z "${CARGO_HOME:-}" ]]; then
    CARGO_HOME="$HOME/.cargo"
    if [[ -d "$REPO/build/gpui-cargo" ]]; then
        CARGO_HOME="$REPO/build/gpui-cargo"
    fi
fi
# Error messages name source files. Without this, they would contain the folders of this computer.
read -ra FLAGS <<< "${RUSTFLAGS:-}"
FLAGS+=("--remap-path-prefix=$REPO=." "--remap-path-prefix=$CARGO_HOME=cargo")
SETTINGS=(
    "CARGO_HOME=$CARGO_HOME"
    "CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$REPO/build/gpui-target}"
    "CARGO_ENCODED_RUSTFLAGS=$(IFS=$'\x1f'; echo "${FLAGS[*]}")"
)

if command -v cargo >/dev/null 2>&1; then
    exec env "${SETTINGS[@]}" cargo "$@"
elif command -v toolbox >/dev/null 2>&1; then
    exec toolbox run --container "${DC_TOOLBOX:-desktop-collections-dev}" \
        env "${SETTINGS[@]}" cargo "$@"
fi
echo "error: cargo is missing. linux/docs/architecture.md lists what the build needs." >&2
exit 1
