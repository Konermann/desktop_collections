#!/bin/sh
# Compiles the whole app, except its entry point, together with a test suite or developer tool.
#
#   sh macos/scripts/compile_with_app.sh <output file> <source folder> [swiftc options]
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
MODULE_CACHE_DIR="${DESKTOP_COLLECTIONS_BUILD_DIR:-$MACOS_DIR/build}/ModuleCache"

if [ "$#" -lt 2 ]; then
  echo "usage: $0 <output file> <source folder> [swiftc options]" >&2
  exit 64
fi
output="$1"
tool_sources="$2"
shift 2

mkdir -p "$(dirname -- "$output")" "$MODULE_CACHE_DIR"
source_list="$output.sources"
trap 'rm -f "$source_list"' EXIT HUP INT TERM
# Quoted, so the repository path may contain spaces.
{
  find "$MACOS_DIR/Sources/DesktopCollections" -name '*.swift' ! -path '*/App/main.swift'
  find "$tool_sources" -name '*.swift'
} | sort | sed 's/.*/"&"/' > "$source_list"

swiftc \
  -target arm64-apple-macos13.0 \
  "$@" \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework ServiceManagement \
  -framework SwiftUI \
  -o "$output" \
  "@$source_list"
