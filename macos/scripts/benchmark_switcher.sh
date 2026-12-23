#!/bin/sh
# Builds the switcher benchmarks with the optimization settings of a release and runs them.
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
BENCH_BINARY="${DESKTOP_COLLECTIONS_BUILD_DIR:-$MACOS_DIR/build}/Benchmarks/DesktopCollectionsBenchmarks"

sh "$MACOS_DIR/scripts/compile_with_app.sh" \
  "$BENCH_BINARY" "$MACOS_DIR/Tests/DesktopCollectionsBenchmarks" \
  -O -whole-module-optimization -num-threads "$(/usr/sbin/sysctl -n hw.ncpu)"

exec "$BENCH_BINARY" "$@"
