# Complexity Reduction Audit

## Scope and Method

This is a deletion-focused audit of the production code under `Sources/DesktopCollections`. It does not propose a new architecture for its own sake. Recommendations are ranked by expected maintenance payoff divided by behavioral risk, and line estimates are **net production lines removed** after any small replacement code is added.

**Implementation status, 2026-07-11:** ranks 1-7 and 9 were completed. The production Swift tree fell from about 12,433 to 11,399 lines, a net reduction of 1,034 lines while adding the shared Parall identity matcher. Ranks 8 and 10 remain intentionally untouched because they protect known settings-layout regressions and requested Spaces diagnostics.

At audit time the tree contained about 12,400 lines of Swift and roughly 58 named controller, coordinator, service, or UI types. The main issue was not oversized files: only the intentional private-API boundary `HammerspoonSpaces.swift` exceeded 500 lines. The more important issue was that the previous ownership refactor created several one-client controllers and forwarding layers that did not actually isolate state.

The existing logic harness covers settings, model building, layout, search, and placement formatting. It does not exercise live AppKit settings tabs, switcher input sessions, Accessibility, or native Spaces. Recommendations that touch those paths explicitly require manual checks or new integration tests first.

## Ranked Summary

| Rank | Cut | Estimated net production lines | Risk | Recommendation |
|---|---|---:|---|---|
| 1 | Delete dead files and unreferenced APIs | 140-155 | Very low | Completed |
| 2 | Fold `SwitcherSessionState` into `SwitcherCoordinator` | 120-135 | Low-medium | Completed |
| 3 | Delete `SwitcherStateController` | 50-65 | Low-medium | Completed |
| 4 | Deduplicate assignment/blocklist refresh pipelines | 45-65 | Low-medium | Completed |
| 5 | Remove dormant native Cmd+Tab configuration | 45-60 | Low, product decision | Completed |
| 6 | Reduce always-on profiler ceremony | 140-220 | Low functional, medium observability | Completed |
| 7 | Collapse the settings AppKit bridge ownership wrappers | 35-50 | Medium | Completed |
| 8 | Replace settings layout repair machinery with one layout policy | 130-175 | Medium-high | Test first |
| 9 | Retire completed settings migrations and manual Codable boilerplate | 70-110 | Medium | Completed |
| 10 | Remove the Spaces diagnostics explorer | 700-950 | High, deletes a requested feature | Do not do by default |

The first four items should remove approximately **355-420 production lines** without deleting a user-visible feature. Ranks 5-7 raise the practical target to roughly **575-750 lines**, depending on whether dormant configuration and detailed profiling are retained.

## 1. Delete Dead Files and Unreferenced APIs

**Exact files and symbols**

- Delete `Sources/DesktopCollections/Settings/PreferencesWindow.swift` and `Sources/DesktopCollections/Switcher/State/SwitcherSettings.swift`. They contain stale comments only; one references the nonexistent `SettingsTabFactory.swift`.
- Delete `Sources/DesktopCollections/Spaces/YabaiWindowMover.swift`. `YabaiWindowMover`, `Result`, `executableURL`, `moveWindow`, and `runYabai` have no callers.
- Delete `SwitcherAppIdentityLookupController.visibleSwitcherApplications`, `switcherBlocklistCandidateApplications`, `isSwitcherBlocked`, and `switcherApplication(forStoredID:runningRecords:runningAppsByID:)` from `Sources/DesktopCollections/Switcher/Identity/SwitcherAppIdentityLookupController.swift`. `isSwitcherBlocked` is used only by the otherwise dead `visibleSwitcherApplications` path.
- Delete `SwitcherDiscoveryController.availableSwitcherApplications` and `runningSwitcherApplications` from `Sources/DesktopCollections/Switcher/Discovery/SwitcherDiscoveryController.swift`.
- Delete `SwitcherModelBuilder.buildRows` from `Sources/DesktopCollections/Switcher/Discovery/SwitcherModelBuilder.swift`; production and tests use `buildModel`.
- Delete `SpacesDiagnosticsController.spacesSummary` from `Sources/DesktopCollections/Spaces/Diagnostics/SpacesDiagnosticsController.swift`.

**Estimated removal:** 140-155 production lines.

**Behavioral risk:** Very low. Repository-wide symbol searches find declarations but no callers. Yabai is not a fallback in the current window-placement path.

**Prerequisite tests:** Run `sh scripts/run_logic_tests.sh`, compile with `./build.sh`, and perform one switcher-open smoke check. No new test should be necessary because these paths cannot currently execute.

**Why simpler is enough:** Keeping an unused alternate window mover and obsolete convenience APIs advertises behavior the program does not have. Git history is the appropriate storage for abandoned implementations.

## 2. Fold `SwitcherSessionState` Into `SwitcherCoordinator`

**Exact files and symbols**

- Move the stored properties from `Sources/DesktopCollections/Switcher/State/SwitcherSessionState.swift` directly onto `SwitcherCoordinator` in `Sources/DesktopCollections/Switcher/State/SwitcherCoordinator.swift`.
- Move `renderer`, `inputController`, `appIdentityService`, and `modifierStateMachine` onto the coordinator too.
- Delete the `session` property and the forwarding accessors from `SwitcherCoordinator.panel` through `parallShortcutAppsCache` (currently the bulk of lines 48-176).
- Replace the remaining explicit `switcherCoordinator.session.*` references in switcher controllers with the coordinator-owned properties.

**Estimated removal:** 120-135 production lines.

**Behavioral risk:** Low-medium. This is a broad mechanical change, but it changes no algorithms or lifetimes: `SwitcherSessionState` has exactly one owner and is never injected or substituted.

**Prerequisite tests:** Add a pure switcher-session test for search reset, selected row/index retention, and Everywhere-row return state. Then run logic tests and manually verify Option+Tab open, Left/Right, Up/Down, search, Enter, Escape, mouse selection, and Everywhere-row modifiers.

**Why simpler is enough:** A one-owner state bag plus two-way forwarding properties is not encapsulation. The coordinator already exposes all of the state, so direct ownership communicates the same contract with one fewer object and no proxy layer.

## 3. Delete `SwitcherStateController`

**Exact files and symbols**

- Delete `Sources/DesktopCollections/Switcher/State/SwitcherStateController.swift` and `SwitcherCoordinator.stateController`.
- Move `captureSwitcherPreviousApplication`, `captureSwitcherAppOrderSnapshot`, `restoreSwitcherAppOrderSnapshot`, and the visible-process queries to their existing owner, `SwitcherActivationController` or `SwitcherActivationService`.
- Have `SwitcherAssignmentActionsController` call the existing `SettingsService.addSwitcherApplication`, `removeSwitcherApplication`, and `isSwitcherApplicationAssignedToEveryCollection` APIs directly.
- Keep one small usage-key/usage-score helper beside app usage ordering, preferably in `SwitcherActivationController`; do not create another controller for it.
- Use `SettingsService.sortSwitcherKnownApps` directly at its current call sites.

**Estimated removal:** 50-65 production lines after the few real helpers are relocated.

**Behavioral risk:** Low-medium. Error handling must remain equivalent when assignment mutations throw.

**Prerequisite tests:** Extend settings logic tests to cover adding/removing an app from Every Collection and duplicate assignment. Add a pure usage-order sorting test, then manually verify abort focus restoration and last-used ordering.

**Why simpler is enough:** `SwitcherStateController` owns no state. Most methods are one-line forwards to `SwitcherActivationService`, `SettingsService`, or `SwitcherAppIdentityLookupController`, which makes callers traverse an extra object without gaining a boundary.

## 4. Deduplicate Assignment and Blocklist Pipelines

**Exact files and symbols**

- In `Sources/DesktopCollections/Switcher/Assignment/SwitcherBlocklistController.swift`, merge `refreshVisibleSwitcherAfterBlocklistChange` and `refreshVisibleSwitcherAfterAssignmentChange` into one `refreshVisibleSwitcherAfterSettingsChange` method. Preserve the only meaningful policy difference, whether an empty selected row should close the panel, as a parameter or a small guard at the caller.
- Consolidate the nearly identical unblocked-running-record filtering in `SwitcherBlocklistController.switcherBlocklistCandidateEntries` and `SwitcherAssignmentRowsController.switcherAssignmentCandidateEntries(runningRecords:)`. Put one record-producing function beside discovery/identity matching and map it to `SwitcherBlockedApp` or `SwitcherKnownApp` at the UI edge.
- Use one shared predicate that accepts an alias-only match only when it resolves to one running record. This is now implemented by `SwitcherIdentityMatcher`; `switcherRecord`, model construction, blocklist filtering, and assignment candidates all reuse it so shared target aliases cannot select multiple Parall siblings.
- In `SwitcherAssignmentControlsController.refreshSwitcherBlocklistControls` and `refreshSwitcherAssignmentControls`, remove lifecycle-style profiler scaffolding as part of rank 6 rather than preserving two variants of it.
- Do not merge all four assignment files merely to reduce file count. `SwitcherAppGridView` rendering and settings mutations are different responsibilities; the duplication above is the actual problem.

**Estimated removal:** 45-65 production lines.

**Behavioral risk:** Low-medium. The visible switcher must retain the selected collection/index after either a blocklist or assignment mutation.

**Prerequisite tests:** Add pure tests for candidate filtering with aliases, blocked IDs, and duplicate Parall records, including two siblings that share a target bundle path but have distinct shortcut IDs. Manually mutate blocklist and assignments while the switcher is open and verify selection preservation, empty-state closing, and scroll preservation.

**Why simpler is enough:** Both settings features consume the same running-record truth and trigger the same visible-model rebuild. Separate copies have already drifted into subtly different empty-selection behavior; one pipeline makes the distinction explicit.

## 5. Remove the Dormant Native Cmd+Tab Configuration

**Exact files and symbols**

- Remove `KeyboardShortcut.defaultNativeCommandTab`, `AppSettings.nativeCommandTabShortcut`, its initializer/Codable entries, and `ShortcutKind.nativeCommandTab` from `Sources/DesktopCollections/Shared/Models/Models.swift` and `Sources/DesktopCollections/Settings/SettingsService.swift`.
- Remove `AppUIState.nativeCommandTabShortcutField` from `Sources/DesktopCollections/App/AppUIState.swift`.
- Remove `HotKeyCoordinator.currentNativeCommandTabShortcut` and its field refresh from `Sources/DesktopCollections/System/HotKeys.swift`.
- Remove the “Old Cmd+Tab” row and handlers from `Sources/DesktopCollections/Settings/Shortcuts/ShortcutSettingsController.swift`.
- Remove the inactive-shortcut test from `Tests/DesktopCollectionsLogicTests/SettingsLogicTests.swift` and update the README statement that it is stored for future use.

**Estimated removal:** 45-60 production lines.

**Behavioral risk:** Low at runtime because this shortcut is deliberately never registered. The risk is product-direction loss if native Cmd+Tab replacement is planned soon. Existing JSON may retain an ignored unknown key safely.

**Prerequisite tests:** Confirm the feature is not on the near-term roadmap. Run shortcut conflict/default tests and manually verify all five active global shortcuts.

**Why simpler is enough:** A setting with UI, persistence, tests, and coordinator plumbing but no effect is inventory, not functionality. Reintroducing it with the actual implementation later is cheaper than maintaining a misleading placeholder now.

## 6. Reduce Always-On Profiler Ceremony

**Exact files and symbols**

- In `Sources/DesktopCollections/Shared/Diagnostics/Profiler.swift`, retain the static threshold-based `DesktopCollectionsProfiler.measure` helper and remove instance IDs, `begin`, `mark`, step timing, and `end` unless a current profiling session demonstrates a continuing need.
- Remove `profileResult`, `defer { profiler.end(...) }`, and fine-grained `profiler.measure` wrappers from `SwitcherDiscoveryController`, `SwitcherRenderingController`, `SwitcherActivationController`, `SwitcherAssignmentControlsController`, `SettingsWindowCoordinator`, `SettingsWindowLayoutController`, `CollectionsController`, and `AppCoordinator`.
- Keep threshold timing only around user-perceived boundaries: switcher discovery, first panel render, settings-window open, and desktop-cache refresh.

**Estimated removal:** 140-220 production lines, including about 55 lines in `Profiler.swift` and repeated call-site scaffolding.

**Behavioral risk:** Low for app behavior, medium for troubleshooting. Timing/log volume changes only.

**Prerequisite tests:** Capture one baseline for startup, Option+Tab time-to-panel, app discovery, panel render, and settings open. After simplification, confirm the four retained measurements still identify regressions and that `debug.log` remains bounded.

**Why simpler is enough:** Detailed profiling was useful while startup and switcher latency were actively unstable. Permanent begin/step/end instrumentation across UI construction obscures control flow and incurs logging work. Four boundary measurements answer the operational question: which user action became slow?

## 7. Collapse the Settings AppKit Bridge Wrappers

**Exact files and symbols**

- In `Sources/DesktopCollections/Settings/SwiftUISettingsWindow.swift`, delete `SettingsTabAppKitBridge` and `SettingsTabAppKitContentOwner`.
- Store `[SettingsTab: NSView]` directly in `DesktopCollectionsSettingsWindowController` or `SettingsWindowCoordinator`; implement cache lookup/build in one method.
- Keep `SettingsTabContentHost` and `SettingsTabContainerView`, which are the real SwiftUI/AppKit boundary. The `SettingsTabContentProvider` protocol can remain, or be replaced with one provider closure if that is clearer.

**Estimated removal:** 35-50 production lines.

**Behavioral risk:** Medium because AppKit view lifetime and tab reuse have caused rendering bugs before.

**Prerequisite tests:** Add a settings-window smoke test or scripted manual checklist that opens every tab twice without resizing, verifies controls remain visible, verifies the same cached view is reused, and checks tab switching at minimum and large window sizes.

**Why simpler is enough:** An owner object containing only `tab` and an optional `view`, itself stored by a bridge object, is equivalent to a dictionary entry. The representable/container pair already supplies the necessary framework bridge.

## 8. Replace Settings Layout Repair Machinery With One Policy

**Exact files and symbols**

- Simplify `Sources/DesktopCollections/Settings/SettingsWindowLayoutController.swift` by deleting detached-view resizing, all-tab height simulation, multi-pass pending scroll restoration, and diagnostic-only layout logging: `resizeSettingsTabItemViewsToContentRect`, `calculateInitialSettingsWindowSizeIfNeeded`, `resizeSettingsWindowToFitAllTabs`, `simulatedSettingsTabContentHeight`, `selectedSettingsTabContentHeight`, `preserveSelectedSettingsTabScrollPosition`, `restorePendingSettingsTabScrollPositionIfNeeded`, `restoreSettingsTabScrollPosition`, `clearPendingSettingsTabScrollPosition`, and `desktopcollectionsLogAppSwitcherLayout`.
- Remove the associated fields in `AppUIState`: `settingsWindowDidCalculateInitialSize`, `isCalculatingSettingsWindowSize`, `isSettingsTabLayoutScheduled`, and the three `pendingSettingsScroll*` values.
- In `SettingsWindowCoordinator.scheduleSettingsTabLayout`, replace the nested two-pass repair with one main-queue layout pass.
- Use one stable settings-window size/minimum and let each `TabScrollView` own overflow. Preserve scroll offset naturally by retaining each tab's view rather than reconstructing it.

**Estimated removal:** 130-175 production lines.

**Behavioral risk:** Medium-high. This machinery was introduced in response to tabs rendering only after a resize and to scroll jumps. It should not be removed before those regressions are reproducibly covered.

**Prerequisite tests:** Automated or repeatable UI checks must cover first open without resizing, first visit to App Switcher and Settings, every tab at laptop and external-display resolutions, removal of an assignment while scrolled, and reopening the window. Only simplify after the standard AppKit scroll layout passes these cases without the repairs.

**Why simpler is enough:** A fixed resizable shell containing independently scrolling tabs should not need to simulate every tab, resize detached cached views, then perform two delayed repairs. If standard layout fails, the underlying container constraints should be corrected once instead of maintaining a repair state machine.

## 9. Retire Completed Settings Migrations and Manual Codable Boilerplate

**Exact files and symbols**

- Establish a minimum supported settings schema and one backup/recovery policy first.
- Once all live settings files are schema 1, remove `AppSettings.switcherCollectionAppsAreManual`, `SettingsStore.migrateManualSwitcherAssignmentsIfNeeded`, and the writes in `SettingsService`.
- If legacy default mappings are no longer supported, remove `SettingsStore.migrateLegacyDefaultsIfNeeded`, `isLegacyDefaultConfiguration`, and `legacyConfigurationName`.
- Move any remaining custom `init(from:)` into an extension so the struct's memberwise initialization stays simple, and use synthesized `Encodable` instead of the manual `encode(to:)` in `Sources/DesktopCollections/Shared/Models/Models.swift`.
- Retain schema versioning and corrupt-file recovery; those are small and protect user data.

**Estimated removal:** 70-110 production lines.

**Behavioral risk:** Medium. Opening an old settings file could change collection mappings or discard old automatic app assignments.

**Prerequisite tests:** Add JSON fixtures for the minimum supported schema, current schema round-trip, unknown future keys, and corrupt-file recovery. Back up the user's current settings before raising the minimum schema.

**Why simpler is enough:** Migration code should have an explicit expiry. Keeping every historical shape indefinitely makes all current settings optional and forces hand-written Codable plumbing. One documented cutoff plus backup recovery is pragmatic for a local app.

## 10. Risky Private-Spaces Work: Do Not Cut by Default

`Sources/DesktopCollections/Spaces/HammerspoonSpaces.swift` is large, but it is not the same kind of overengineering as the switcher forwarding layers. `SpaceService` and `SwitcherPlacementService` rely on a small core of its private SkyLight/SLS functionality, while `SpacesDiagnosticsController` exposes the larger Hammerspoon-style API surface that was explicitly requested.

If the Spaces API explorer is no longer a product feature, a deliberate removal could delete:

- `Sources/DesktopCollections/Spaces/Diagnostics/SpacesDiagnosticsController.swift`;
- `Sources/DesktopCollections/Spaces/Diagnostics/SpacesOutputFormatter.swift`;
- `SpacesCommand` and diagnostics UI state;
- diagnostic-only Mission Control operations such as toggle/open/close, AX tree capture, add/remove/goto space, watcher output, and saved Mission Control wait controls;
- the private helper/symbol paths used only by those operations.

**Estimated removal:** 700-950 production lines after retaining the runtime methods needed for display-space caching and placement.

**Behavioral risk:** High. This deletes a visible settings tab and requested capabilities, and private API call graphs are difficult to validate statically.

**Prerequisite tests:** Before any cut, create a call graph from every public `HammerspoonSpaces` method to loaded SLS/CoreDock symbols, and add live-macOS smoke checks for desktop cache refresh, window-space lookup, app placement status, and forced window movement. Confirm explicitly that the diagnostic explorer is no longer wanted.

**Why the current complexity may be enough:** Private macOS Spaces behavior genuinely needs compatibility fallbacks and tightly controlled unsafe symbol loading. Splitting the file solely to satisfy a line target would distribute risk without deleting complexity. The correct simplification is removing an unwanted capability wholesale, not rearranging its private functions.

## Areas to Preserve

- Preserve the Parall-specific identity path in `SwitcherDiscoveryController`, `SwitcherAppIdentityLookupController`, `ParallShortcutApp`, and `SwitcherDiscoveryDiagnosticsController` for now. Multiple wrappers can share bundle IDs, executable paths, and process identities; this is observed platform behavior, not speculative abstraction. Simplify it only after fixtures represent Firefox and VS Code variants, same-icon variants, restart-stable IDs, and the known Parall environment-marker bug.
- Preserve `SwitcherLayoutEngine`, `SwitcherRowDisplayPlanner`, `SwitcherSearchEngine`, `SwitcherModifierStateMachine`, and the placement formatters. These are small, pure, independently tested policy units that reduce AppKit coupling.
- Preserve secure local storage and bounded diagnostics. Their code is small relative to the data-loss and privacy problems they prevent.
- Do not split `SwitcherPlacementService` or `HammerspoonSpaces` merely because they approach or exceed 500 lines. Extract only a pure parser or stable external boundary; moving methods between files does not reduce complexity.

## Original Recommended Execution Order

1. Delete rank 1 and run the existing quality gate.
2. Add the session-state and candidate-filtering tests, then implement ranks 2-4 together. Target at least 350 net production lines removed.
3. Decide whether dormant native Cmd+Tab configuration is still a committed feature. Remove it if not.
4. Record one performance baseline, then reduce profiler ceremony while keeping four boundary timings.
5. Add settings-window UI regression coverage before touching the SwiftUI/AppKit bridge or layout repair code.
6. Set an explicit settings migration cutoff before simplifying Codable or migration behavior.
7. Treat removal of Spaces diagnostics as a separate product decision, never as routine cleanup.

This order favors deletion that the compiler and existing tests can validate first. It avoids the common failure mode of replacing visible boilerplate with a new framework, protocol hierarchy, or state-management abstraction that is larger than what it removed.
