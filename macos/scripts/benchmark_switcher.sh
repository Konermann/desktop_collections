#!/bin/sh
# Measures how long the switcher keeps you waiting, with release optimizations. Takes about a minute.
#
#   sh macos/scripts/benchmark_switcher.sh [--json]
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
BENCH_BINARY="${DESKTOP_COLLECTIONS_BUILD_DIR:-$MACOS_DIR/build}/Benchmarks/DesktopCollectionsBenchmarks"

sh "$MACOS_DIR/scripts/compile_with_app.sh" \
  "$BENCH_BINARY" "$MACOS_DIR/Tests/DesktopCollectionsBenchmarks" \
  "$MACOS_DIR/Tools/Screenshots/DemoApplication.swift" \
  -O -whole-module-optimization -num-threads "$(/usr/sbin/sysctl -n hw.ncpu)" >&2

exec "$BENCH_BINARY" "$@"
