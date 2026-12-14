#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTAINER="${DC_TOOLBOX:-desktop-collections-dev}"
CARGO_TARGET="${CARGO_TARGET_DIR:-$REPO/build/gpui-target}"
CARGO_HOME_DIR="${CARGO_HOME:-$REPO/build/gpui-cargo}"

RUN_TESTS=1
RESTART_MODE="--restart"
OPEN_SETTINGS=""

for arg in "$@"; do
    case "$arg" in
        --settings)
            OPEN_SETTINGS="--settings"
            ;;
        --no-restart)
            RESTART_MODE="--no-restart"
            ;;
        --skip-tests)
            RUN_TESTS=0
            ;;
        -h|--help)
            cat <<'EOF'
Usage: linux/rebuild.sh [--settings] [--no-restart] [--skip-tests]

Rebuilds the pure-Rust Desktop Collections binary inside the desktop-collections-dev
Toolbx (or natively if cargo is installed on the host), runs unit tests, installs
the updated binary via linux/setup.py, and automatically restarts Desktop Collections.

Options:
  --settings    Open the Settings window after restarting
  --no-restart  Install the rebuilt binary without restarting the running app
  --skip-tests  Skip cargo test
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

run_cargo() {
    if command -v cargo >/dev/null 2>&1; then
        env "${CARGO_ENV[@]}" cargo "$@"
    else
        toolbox run --container "$CONTAINER" env "${CARGO_ENV[@]}" cargo "$@"
    fi
}

CARGO_ENV=("CARGO_TARGET_DIR=$CARGO_TARGET")
CARGO_FLAGS=(--manifest-path "$REPO/linux/Cargo.toml" --release --locked)
if [[ -d "$CARGO_HOME_DIR" ]]; then
    CARGO_ENV+=("CARGO_HOME=$CARGO_HOME_DIR")
    if [[ "${DC_CARGO_OFFLINE:-1}" == "1" ]]; then
        CARGO_FLAGS+=(--offline)
    fi
fi

echo "==> Building Desktop Collections ($CARGO_TARGET/release/desktop-collections)"
run_cargo build "${CARGO_FLAGS[@]}"

if [[ "$RUN_TESTS" -eq 1 ]]; then
    echo "==> Running unit tests"
    run_cargo test "${CARGO_FLAGS[@]}"
fi

echo "==> Installing and restarting Desktop Collections"
INSTALL_ARGS=(
    "$REPO/linux/setup.py" install
    "$CARGO_TARGET/release/desktop-collections"
    "$RESTART_MODE"
)
if [[ -n "$OPEN_SETTINGS" ]]; then
    INSTALL_ARGS+=("$OPEN_SETTINGS")
fi
python3 "${INSTALL_ARGS[@]}"
