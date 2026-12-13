#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTAINER="${DC_TOOLBOX:-desktop-collections-dev}"
BUILD_CMAKE="$REPO/build/linux-gpui-platform"
CARGO_TARGET="$REPO/build/gpui-target"
CARGO_HOME_DIR="$REPO/build/gpui-cargo"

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

Rebuilds the KDE companion and GPUI frontend inside the desktop-collections-dev
Toolbx, runs unit tests, installs the updated binaries via linux/setup.py, and
automatically restarts Desktop Collections.

Options:
  --settings    Open the Settings window after restarting
  --no-restart  Install the rebuilt binaries without restarting the running app
  --skip-tests  Skip ctest and cargo test
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

echo "==> Building KDE companion ($BUILD_CMAKE)"
if [[ ! -f "$BUILD_CMAKE/build.ninja" ]]; then
    toolbox run --container "$CONTAINER" \
        cmake -S "$REPO/linux" -B "$BUILD_CMAKE" -G Ninja -DCMAKE_BUILD_TYPE=Release
fi
toolbox run --container "$CONTAINER" cmake --build "$BUILD_CMAKE"

CARGO_ENV=("CARGO_TARGET_DIR=$CARGO_TARGET")
CARGO_FLAGS=(--manifest-path "$REPO/linux/gpui/Cargo.toml" --release --locked)
if [[ -d "$CARGO_HOME_DIR" ]]; then
    CARGO_ENV+=("CARGO_HOME=$CARGO_HOME_DIR")
    CARGO_FLAGS+=(--offline)
fi

echo "==> Building GPUI frontend ($CARGO_TARGET/release/desktop-collections-gpui)"
toolbox run --container "$CONTAINER" env "${CARGO_ENV[@]}" \
    cargo build "${CARGO_FLAGS[@]}"

if [[ "$RUN_TESTS" -eq 1 ]]; then
    echo "==> Running unit tests"
    toolbox run --container "$CONTAINER" ctest --test-dir "$BUILD_CMAKE" --output-on-failure
    toolbox run --container "$CONTAINER" env "${CARGO_ENV[@]}" \
        cargo test "${CARGO_FLAGS[@]}"
fi

echo "==> Installing and restarting Desktop Collections"
INSTALL_ARGS=(
    "$REPO/linux/setup.py" install-gpui
    "$CARGO_TARGET/release/desktop-collections-gpui"
    "$BUILD_CMAKE/desktop-collections"
    "$RESTART_MODE"
)
if [[ -n "$OPEN_SETTINGS" ]]; then
    INSTALL_ARGS+=("$OPEN_SETTINGS")
fi
python3 "${INSTALL_ARGS[@]}"
