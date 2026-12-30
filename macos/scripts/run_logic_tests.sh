#!/bin/sh
# Builds and runs the unit tests in macos/Tests/DesktopCollectionsLogicTests.
#
#   sh macos/scripts/run_logic_tests.sh [words in the name of a test]
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
TEST_BINARY="${DESKTOP_COLLECTIONS_BUILD_DIR:-$MACOS_DIR/build}/LogicTests/DesktopCollectionsLogicTests"

sh "$MACOS_DIR/scripts/compile_with_app.sh" \
  "$TEST_BINARY" "$MACOS_DIR/Tests/DesktopCollectionsLogicTests" \
  -j"$(/usr/sbin/sysctl -n hw.ncpu)"

"$TEST_BINARY" "$@"
