#!/bin/sh
set -eu

MACOS_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
BUILD_DIR="$MACOS_DIR/build/LogicTests"
MODULE_CACHE_DIR="$MACOS_DIR/build/ModuleCache"
TEST_BINARY="$BUILD_DIR/DesktopCollectionsLogicTests"
SOURCE_ROOT="$MACOS_DIR/Sources/DesktopCollections"

mkdir -p "$BUILD_DIR" "$MODULE_CACHE_DIR"

swiftc \
  -module-cache-path "$MODULE_CACHE_DIR" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework CoreGraphics \
  -framework ServiceManagement \
  -o "$TEST_BINARY" \
  "$SOURCE_ROOT"/Spaces/SpaceTypes.swift \
  "$SOURCE_ROOT"/Spaces/FullscreenSpaceOriginTracker.swift \
  "$SOURCE_ROOT"/Spaces/NativeDesktopOrder.swift \
  "$SOURCE_ROOT"/Spaces/NativeDesktopSpaceMap.swift \
  "$SOURCE_ROOT"/Spaces/WorkspaceNameFormatter.swift \
  "$SOURCE_ROOT"/Collections/CollectionSpaceReconciliationPlan.swift \
  "$SOURCE_ROOT"/App/AppEnums.swift \
  "$SOURCE_ROOT"/Onboarding/OnboardingPolicy.swift \
  "$SOURCE_ROOT"/Spaces/Diagnostics/SpacesCommandCapability.swift \
  "$SOURCE_ROOT"/Shared/Models/Models.swift \
  "$SOURCE_ROOT"/Shared/ApplicationBundleMetadata.swift \
  "$SOURCE_ROOT"/Shared/SecureLocalStorage.swift \
  "$SOURCE_ROOT"/Shared/UI/WidthAwareSettingsGroupView.swift \
  "$SOURCE_ROOT"/Shared/UI/ViewHelpers.swift \
  "$SOURCE_ROOT"/Settings/SettingsTypes.swift \
  "$SOURCE_ROOT"/Settings/ApplicationLinkSettingsMutations.swift \
  "$SOURCE_ROOT"/Settings/SettingsStore.swift \
  "$SOURCE_ROOT"/Settings/SettingsReset.swift \
  "$SOURCE_ROOT"/Settings/SettingsService.swift \
  "$SOURCE_ROOT"/Settings/SwitcherSettingsService.swift \
  "$SOURCE_ROOT"/Settings/Shortcuts/ShortcutField.swift \
  "$SOURCE_ROOT"/System/DirectCollectionShortcutPolicy.swift \
  "$SOURCE_ROOT"/Spaces/SpaceSwitcher.swift \
  "$SOURCE_ROOT"/Links/LinkRoutingPolicy.swift \
  "$SOURCE_ROOT"/Links/LinkDeliveryPipelinePolicy.swift \
  "$SOURCE_ROOT"/Links/BrowserInitialTabCleanupPolicy.swift \
  "$SOURCE_ROOT"/Links/IncomingLinkPolicy.swift \
  "$SOURCE_ROOT"/Links/RoutedApplicationPathPolicy.swift \
  "$SOURCE_ROOT"/Switcher/Activation/SwitcherActivationService.swift \
  "$SOURCE_ROOT"/Switcher/Activation/CollectionWindowPolicy.swift \
  "$SOURCE_ROOT"/Switcher/Activation/SwitcherIconClickResolver.swift \
  "$SOURCE_ROOT"/Switcher/Activation/SwitcherLaunchTargetPolicy.swift \
  "$SOURCE_ROOT"/Switcher/Activation/SwitcherSpaceTransitionPolicy.swift \
  "$SOURCE_ROOT"/Switcher/Layout/SwitcherLayoutEngine.swift \
  "$SOURCE_ROOT"/Switcher/Layout/SwitcherUsageSizingPolicy.swift \
  "$SOURCE_ROOT"/Statistics/UsageStatisticsModels.swift \
  "$SOURCE_ROOT"/Statistics/UsageStatisticsStore.swift \
  "$SOURCE_ROOT"/Statistics/UsageStatisticsLedger.swift \
  "$SOURCE_ROOT"/Switcher/Input/SwitcherModifierStateMachine.swift \
  "$SOURCE_ROOT"/Switcher/Input/SwitcherScrollAccumulator.swift \
  "$SOURCE_ROOT"/Switcher/Discovery/SwitcherModelBuilder.swift \
  "$SOURCE_ROOT"/Switcher/Discovery/SwitcherEverywhereWindowPlanner.swift \
  "$SOURCE_ROOT"/Switcher/Discovery/SwitcherSearchOnlyWindowPlanner.swift \
  "$SOURCE_ROOT"/Switcher/Discovery/SwitcherUnexpectedItemPlanner.swift \
  "$SOURCE_ROOT"/Switcher/Assignment/SwitcherAppGridLayout.swift \
  "$SOURCE_ROOT"/Switcher/Assignment/SwitcherAppGridItemView.swift \
  "$SOURCE_ROOT"/Switcher/Assignment/SwitcherAppGridView.swift \
  "$SOURCE_ROOT"/Switcher/Identity/SwitcherIdentityMatcher.swift \
  "$SOURCE_ROOT"/Switcher/Identity/SwitcherIconSourceResolver.swift \
  "$SOURCE_ROOT"/Switcher/Search/SwitcherSearchEngine.swift \
  "$SOURCE_ROOT"/Switcher/Placement/SwitcherKnownWindows.swift \
  "$SOURCE_ROOT"/Switcher/Placement/SwitcherPlacementCacheKey.swift \
  "$SOURCE_ROOT"/Switcher/Placement/SwitcherPlacementStatusFormatter.swift \
  "$SOURCE_ROOT"/Switcher/Placement/SwitcherUnexpectedPlacementFormatter.swift \
  "$SOURCE_ROOT"/Switcher/Layout/SwitcherRowDisplayPlanner.swift \
  "$MACOS_DIR"/Tests/DesktopCollectionsLogicTests/*.swift

"$TEST_BINARY"
