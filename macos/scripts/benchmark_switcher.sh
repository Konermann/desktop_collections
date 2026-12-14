#!/bin/sh
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
BUILD_DIR="$MACOS_DIR/build/Benchmarks"
MODULE_CACHE_DIR="$MACOS_DIR/build/ModuleCache"
BENCH_BINARY="$BUILD_DIR/DesktopCollectionsBenchmarks"
SOURCE_ROOT="$MACOS_DIR/Sources/DesktopCollections"

mkdir -p "$BUILD_DIR" "$MODULE_CACHE_DIR"

swiftc \
  -O \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework CoreGraphics \
  -o "$BENCH_BINARY" \
  "$SOURCE_ROOT"/Spaces/SpaceTypes.swift \
  "$SOURCE_ROOT"/Spaces/FullscreenSpaceOriginTracker.swift \
  "$SOURCE_ROOT"/Spaces/WorkspaceNameFormatter.swift \
  "$SOURCE_ROOT"/App/AppEnums.swift \
  "$SOURCE_ROOT"/Settings/SettingsTypes.swift \
  "$SOURCE_ROOT"/Shared/Models/Models.swift \
  "$SOURCE_ROOT"/Shared/SecureLocalStorage.swift \
  "$SOURCE_ROOT"/Statistics/UsageStatisticsModels.swift \
  "$SOURCE_ROOT"/Statistics/UsageStatisticsStore.swift \
  "$SOURCE_ROOT"/Statistics/UsageStatisticsLedger.swift \
  "$SOURCE_ROOT"/Switcher/Activation/SwitcherActivationService.swift \
  "$SOURCE_ROOT"/Switcher/Identity/SwitcherIdentityMatcher.swift \
  "$SOURCE_ROOT"/Switcher/Identity/SwitcherIconSourceResolver.swift \
  "$SOURCE_ROOT"/Switcher/Identity/SwitcherIconCache.swift \
  "$SOURCE_ROOT"/Switcher/Discovery/SwitcherModelBuilder.swift \
  "$SOURCE_ROOT"/Switcher/Discovery/SwitcherEverywhereWindowPlanner.swift \
  "$SOURCE_ROOT"/Switcher/Discovery/SwitcherSearchOnlyWindowPlanner.swift \
  "$SOURCE_ROOT"/Switcher/Discovery/SwitcherUnexpectedItemPlanner.swift \
  "$SOURCE_ROOT"/Switcher/Layout/SwitcherLayoutEngine.swift \
  "$SOURCE_ROOT"/Switcher/Layout/SwitcherRowDisplayPlanner.swift \
  "$SOURCE_ROOT"/Switcher/Layout/SwitcherUsageSizingPolicy.swift \
  "$SOURCE_ROOT"/Switcher/Placement/SwitcherKnownWindows.swift \
  "$SOURCE_ROOT"/Switcher/Placement/SwitcherPlacementStatusFormatter.swift \
  "$SOURCE_ROOT"/Switcher/Placement/SwitcherUnexpectedPlacementFormatter.swift \
  "$SOURCE_ROOT"/Switcher/Search/SwitcherSearchEngine.swift \
  "$SOURCE_ROOT"/Switcher/Rendering/SwitcherIconView.swift \
  "$SOURCE_ROOT"/Switcher/Rendering/SwitcherViews.swift \
  "$SOURCE_ROOT"/Switcher/Rendering/SwitcherRowViews.swift \
  "$SOURCE_ROOT"/Switcher/Rendering/SwitcherRenderer.swift \
  "$MACOS_DIR"/Tests/DesktopCollectionsBenchmarks/*.swift

exec "$BENCH_BINARY" "$@"
