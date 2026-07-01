#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BUILD_DIR="$ROOT_DIR/build/LogicTests"
MODULE_CACHE_DIR="$ROOT_DIR/build/ModuleCache"
TEST_BINARY="$BUILD_DIR/SpaceSetsLogicTests"

mkdir -p "$BUILD_DIR" "$MODULE_CACHE_DIR"

swiftc \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework CoreGraphics \
  -framework ServiceManagement \
  -o "$TEST_BINARY" \
  "$ROOT_DIR"/Sources/SpaceSets/SpaceTypes.swift \
  "$ROOT_DIR"/Sources/SpaceSets/Models.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SettingsStore.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SettingsService.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SettingsServiceCollections.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SettingsServiceShortcuts.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SettingsServiceSwitcher.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SpaceSwitcher.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SwitcherActivationService.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SwitcherLayoutEngine.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SwitcherModifierStateMachine.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SwitcherModelBuilder.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SwitcherPlacementStatusFormatter.swift \
  "$ROOT_DIR"/Sources/SpaceSets/SwitcherRowDisplayPlanner.swift \
  "$ROOT_DIR"/Tests/SpaceSetsLogicTests/main.swift

"$TEST_BINARY"
