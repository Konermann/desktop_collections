#!/usr/bin/env bash
# Build, test, install, and restart Desktop Collections from this checkout.
set -euo pipefail

LINUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="${CARGO_TARGET_DIR:-$LINUX_DIR/../build/gpui-target}"
RUN_TESTS=1
INSTALL_OPTIONS=(--restart)

for option in "$@"; do
    case "$option" in
        --settings) INSTALL_OPTIONS+=(--settings) ;;
        --no-restart) INSTALL_OPTIONS=(--no-restart) ;;
        --skip-tests) RUN_TESTS=0 ;;
        -h | --help)
            echo "Usage: linux/rebuild.sh [--settings] [--no-restart] [--skip-tests]"
            echo "  --settings    Open Settings after the restart"
            echo "  --no-restart  Install without restarting the app"
            echo "  --skip-tests  Do not run the tests"
            exit 0
            ;;
        *)
            echo "Unknown option: $option" >&2
            exit 2
            ;;
    esac
done

FLAGS=(--manifest-path "$LINUX_DIR/Cargo.toml" --release --locked)
echo "==> Building"
"$LINUX_DIR/scripts/cargo.sh" build "${FLAGS[@]}"
if [[ "$RUN_TESTS" -eq 1 ]]; then
    echo "==> Testing"
    "$LINUX_DIR/scripts/cargo.sh" test "${FLAGS[@]}"
fi
echo "==> Installing"
python3 -I "$LINUX_DIR/setup.py" install "$TARGET/release/desktop-collections" "${INSTALL_OPTIONS[@]}"
