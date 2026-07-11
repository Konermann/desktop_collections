# App and Window Identity Flow

This document describes how SpaceSets turns configured applications, running macOS processes, and windows into app-switcher items. It also documents the Parall shortcut ambiguity that requires special handling.

## Identity Vocabulary

SpaceSets uses several identifiers for different jobs. They are related, but they are not interchangeable.

| Term | Current type or source | Lifetime | Purpose |
| --- | --- | --- | --- |
| Configured app | `SwitcherKnownApp` in `AppSettings.switcherCollectionApps` | Persisted in `settings.json` | Remembers an app name and ID assigned to a collection. |
| Primary or stable ID | `SwitcherAppIdentityLookupController.switcherAppIdentifier(for:)` | Expected to survive a process restart | Prefers the normalized app bundle path, then executable path, bundle identifier, and localized name. |
| Parall shortcut ID | `ParallShortcutApp.bundleID` | Stable while the shortcut bundle remains installed | Distinguishes a Parall shortcut from its target app and from sibling shortcuts. |
| Runtime ID | `__spacesets_runtime_pid__:<pid>:<stableID>` | Current process only | Prevents two unresolved running processes with the same ID from collapsing into one switcher item. |
| Alias | `SwitcherRunningAppRecord.aliases` | Rebuilt during discovery | Connects paths, bundle IDs, names, Parall metadata, and runtime IDs during matching. |
| Process | `NSRunningApplication` | Current launch only | Supplies PID, bundle URL, executable URL, bundle ID, name, icon, and activation APIs. |
| Window | Core Graphics/SLS `WindowID` | Current window only | Identifies an individual window for placement and Space lookup. Windows are associated with an app by owner PID. |

The word **stable** in `SwitcherRunningAppRecord.stableID` means stable relative to the running app's bundle/executable identity. It does not guarantee that the value uniquely identifies a Parall shortcut. Several Parall processes may expose the same target app path and therefore receive the same `stableID`.

## End-to-End Flow

```mermaid
flowchart TD
    Settings["AppSettings.switcherCollectionApps<br/>collection key -> SwitcherKnownApp"]
    Workspace["NSWorkspace.shared.runningApplications"]
    Base["SwitcherDiscoveryController<br/>baseRunningSwitcherApplications()"]
    Scan["ParallShortcutScanner<br/>scan /Applications and user Applications"]
    Stable["SwitcherAppIdentityLookupController<br/>switcherAppIdentifier(for:)"]
    Inspect["SwitcherDiscoveryDiagnosticsController<br/>processIdentityLines(forProcessIDs:shortcuts:)"]
    Resolve["SwitcherAppIdentityLookupController<br/>parallShortcut(...)"]
    Pending["PendingSwitcherRunningAppRecord"]
    Duplicate{"Final app ID occurs<br/>more than once?"}
    Record["SwitcherRunningAppRecord<br/>stable app or Parall shortcut ID"]
    Runtime["SwitcherRunningAppRecord<br/>PID-based runtime ID"]
    Model["SwitcherModelBuilder"]
    Item["SwitcherItem<br/>running or launchable"]
    Windows["SwitcherPlacementService<br/>WindowID discovery by owner PID"]
    Spaces["HammerspoonSpaces<br/>windowSpaces(WindowID)"]
    Render["SwitcherRenderingController<br/>name, icon, collection/Space state"]

    Workspace --> Base
    Base --> Stable
    Scan --> Resolve
    Stable --> Resolve
    Resolve --> Pending
    Inspect --> Resolve
    Pending --> Duplicate
    Duplicate -- "No" --> Record
    Duplicate -- "Yes" --> Runtime
    Record --> Model
    Runtime --> Model
    Settings --> Model
    Model --> Item
    Item --> Windows
    Windows --> Spaces
    Item --> Render
    Spaces --> Render
```

### 1. Discover running app processes

`SwitcherDiscoveryController.baseRunningSwitcherApplications()` starts from `NSWorkspace.shared.runningApplications` and keeps regular, non-terminated applications other than SpaceSets itself. Each entry is an `NSRunningApplication`, so discovery is initially process-based.

For every process, `SwitcherAppIdentityLookupController.switcherAppIdentifier(for:)` chooses the first available value in this order:

1. Normalized `NSRunningApplication.bundleURL` path.
2. `NSRunningApplication.executableURL.path`.
3. `NSRunningApplication.bundleIdentifier`.
4. `NSRunningApplication.localizedName`.

`switcherAppIdentifiers(for:)` also collects all available forms as aliases. Path-first identity is important for separately installed ordinary app copies because different `.app` paths can remain distinct even when their bundle identifiers or executables are similar.

### 2. Discover Parall shortcut bundles

`ParallShortcutScanner` scans `/Applications` and the user's application directories for top-level `.app` bundles whose `Info.plist` contains both `CFBundleIdentifier` and `ParallAppBundleId`. It builds a `ParallShortcutApp` from:

- `bundleURL`, `bundleID`, and display name for the shortcut itself;
- `targetBundleID` for the underlying app;
- optional `ParallExecutable`, `ParallHomeDirectory`, `ParallDataStorage`, and `ParallArguments` values.

The scan is cached in `SwitcherAppIdentityService.parallShortcutAppsCache` and cleared through `SwitcherAppIdentityCacheController.clearSwitcherAppIdentityCaches()`.

### 3. Resolve a running process to a Parall shortcut

```mermaid
flowchart TD
    App["NSRunningApplication"]
    Stable["stableID from bundle path / executable / bundle ID / name"]
    Candidates["parallShortcutCandidates(...)"]
    CandidateRule["Candidate when target bundle ID,<br/>executable path, or installed target path matches"]
    PS["/bin/ps -ww -E<br/>for candidate PIDs only"]
    Recognize["Recognize bundle, home, data,<br/>and argument markers"]
    Sanitize["Map every recognized shortcut<br/>to its shortcut bundle ID"]
    ExactBundle{"Exactly one candidate shortcut<br/>bundle ID remains?"}
    Shortcut["Resolved ParallShortcutApp"]
    Unknown["Unresolved variant<br/>retain target stableID"]
    Raw["Raw process line supplied outside<br/>the production discovery pipeline"]
    Defensive{"Exactly one raw home/data/<br/>argument marker matches?"}

    App --> Stable
    App --> Candidates
    Stable --> Candidates
    CandidateRule --> Candidates
    Candidates -- "none" --> Unknown
    Candidates -- "one or more" --> PS
    PS --> Recognize
    Recognize --> Sanitize
    Sanitize --> ExactBundle
    ExactBundle -- "Yes" --> Shortcut
    ExactBundle -- "No or ambiguous" --> Unknown
    Raw -.->|defensive / legacy path| Defensive
    Defensive -- "Yes" --> Shortcut
    Defensive -- "No or ambiguous" --> Unknown
```

`parallShortcutCandidates(for:stableID:shortcuts:)` first narrows the shortcut list using target bundle ID, executable path, or the installed target application's path. These checks intentionally cast a wide net because a running shortcut may look like its target application to `NSRunningApplication`.

Only candidate PIDs are inspected with `/bin/ps -ww -E`. `SwitcherDiscoveryDiagnosticsController.processIdentityLines(forProcessIDs:shortcuts:)` immediately checks every fetched line against every known shortcut marker. For each shortcut with any recognized marker, the sanitizer emits only that shortcut's `ParallShortcutApp.bundleID`. Raw commands, paths, arguments, and environment variables are not retained in `SwitcherAppIdentityService.processIdentityLineCache` or written to the duplicate diagnostics log.

The known markers are:

- `__CFBundleIdentifier=<shortcut bundle ID>`;
- `XPC_SERVICE_NAME=application.<shortcut bundle ID>.`;
- the shortcut bundle ID itself;
- configured home directory, data storage path, and argument strings returned by `shortcutProcessMarkers(for:)`.

In the current production path, `parallShortcut(for:stableID:shortcuts:processLine:)` therefore receives a space-separated set of sanitized shortcut bundle IDs, not the raw process environment. It resolves the process only when exactly one candidate's shortcut bundle ID is present. Zero or multiple matching bundle IDs remain ambiguous and produce no shortcut match.

`parallShortcut` also contains a later `shortcutProcessMarkers(for:)` branch that can match a home directory, data path, or argument directly in a raw `processLine`. That branch is defensive/legacy behavior for callers that provide an unsanitized line. It is not normally reached through the current `SwitcherDiscoveryDiagnosticsController.processIdentityLines` pipeline because those raw markers have already been converted into shortcut bundle IDs.

When resolution succeeds, `SwitcherDiscoveryController.makeSwitcherRunningAppRecords(from:)` changes the pending record's ID to the shortcut's bundle ID, adds the shortcut aliases, and stores PID-keyed display-name and icon-path overrides. The icon override points to the shortcut bundle path, so the shortcut's icon is used instead of the target process's potentially misleading `NSRunningApplication.icon`.

## The Parall Variant Bug

### Why variants collapse

A Parall shortcut bundle can have a unique label, icon, bundle ID, home directory, and data path while its launched process still reports the underlying target application's identity. For example, several Firefox shortcuts may all expose the same Firefox bundle URL, executable URL, or target bundle identifier through `NSRunningApplication`.

Without the marker-resolution step, the processes therefore produce the same primary `stableID`. That causes several visible failures downstream:

- multiple shortcut variants appear to be the same configured app;
- assignment matching can place every variant into a collection assigned to only one variant;
- names and icons can come from the target app rather than the selected shortcut;
- relaunch may open the target or another same-named shortcut instead of the intended shortcut.

This remains a possible **current fallback path**, not only a historical concern. Marker resolution depends on Parall metadata being present in a scanned top-level shortcut bundle and on the running process exposing exactly one recognized marker. Missing metadata, changed Parall behavior, shortcuts outside the scanned directories, or multiple matching markers leave the process unresolved.

### Runtime PID fallback

```mermaid
flowchart TD
    Pending["Pending records after Parall resolution"]
    Group["Count records by pending record.id"]
    Unique["Unique ID<br/>record.id stays stable/shortcut ID"]
    Duplicate["Duplicate ID<br/>usually shared target identity"]
    Runtime["record.id =<br/>__spacesets_runtime_pid__:PID:stableID"]
    Aliases["aliases include runtime ID<br/>and ordinary app identifiers"]
    UI["Both processes remain visible<br/>during this run"]
    Restart["Process exits and restarts"]
    NewPID["New PID -> different runtime ID"]
    Persisted["Old PID-based SwitcherKnownApp.id<br/>cannot identify the same variant by itself"]

    Pending --> Group
    Group -- "count = 1" --> Unique
    Group -- "count > 1" --> Duplicate
    Duplicate --> Runtime
    Runtime --> Aliases
    Aliases --> UI
    Runtime --> Restart
    Restart --> NewPID
    NewPID --> Persisted
```

After pending records are built, `SwitcherDiscoveryController` counts their final IDs. If an ID occurs more than once, each affected `SwitcherRunningAppRecord.id` becomes `__spacesets_runtime_pid__:<pid>:<stableID>` and `usesRuntimeIdentifier` becomes `true`. The UI appends `(PID <pid>)` to the name through `switcherAppName(for:)`.

This fallback solves one narrow problem: duplicate records and assignment candidates receive distinct IDs during the current run. Running `SwitcherItem` values are also kept apart by their PID-based `dedupeKey`. It does **not** create a durable variant identity. macOS assigns a new PID on every launch and may reuse old PIDs later. A PID-derived ID saved as `SwitcherKnownApp.id` therefore cannot mean “Firefox 4” across restarts.

`stableIDFromSwitcherRuntimeIdentifier(_:)` deliberately strips the PID when resolving aliases or launch URLs. That recovers the underlying target identity, but it also recovers the original ambiguity. A durable Parall assignment requires successful resolution to the distinct shortcut bundle ID or bundle path before it is saved.

## Persisted Assignments and Runtime Matching

```mermaid
flowchart LR
    Candidate["Assignment candidate<br/>SwitcherRunningAppRecord"]
    Known["SwitcherKnownApp<br/>id = record.id, name = resolved display name"]
    Service["SettingsService.addSwitcherApplication"]
    JSON["AppSettings.switcherCollectionApps<br/>in settings.json"]
    Equivalent["switcherEquivalentIdentifiers(forStoredID:)"]
    Direct{"Direct running ID match?"}
    Alias{"Exactly one alias match?"}
    Running["Use running SwitcherItem"]
    Dormant["Create non-running SwitcherItem<br/>with switcherLaunchURL(for:)"]

    Candidate --> Known --> Service --> JSON
    JSON --> Equivalent --> Direct
    Direct -- "Yes" --> Running
    Direct -- "No" --> Alias
    Alias -- "One" --> Running
    Alias -- "Zero or multiple" --> Dormant
```

The settings UI creates candidates in `SwitcherAssignmentRowsController.switcherAssignmentCandidateEntries(runningRecords:)`. It persists `SwitcherKnownApp(id: record.id, name: switcherAppName(for: record))` through `SwitcherAssignmentActionsController`, `SwitcherStateController`, and `SettingsService`. Collection keys are configuration UUID strings, plus the special Every Collection key.

`SwitcherModelBuilder` joins persisted entries with current `SwitcherModelRunningItem` values. Matching uses:

1. `switcherEquivalentIdentifiers(forStoredID:)` for persisted aliases;
2. a direct current record ID match;
3. an alias intersection only when exactly one running record matches.

The uniqueness requirement prevents SpaceSets from silently choosing the wrong Parall sibling. If no unique running match exists, the configured entry remains a non-running `SwitcherItem` even if an ambiguous target process is running.

### Residual broad-alias filtering

That uniqueness guarantee does not apply to every identity predicate. `SwitcherAppIdentityLookupController.switcherRecord(_:isAssignedBy:runningRecords:)` returns `true` as soon as either the record ID matches or **any** record alias intersects an equivalent stored-ID set. Its `runningRecords` parameter is currently unused, so the method never counts sibling matches and never rejects an ambiguous alias intersection.

This broad predicate is used by blocklist and candidate filtering in:

- `SwitcherDiscoveryController.switcherRunningAppRecords(includeBlocked:)`;
- `SwitcherAppIdentityLookupController.switcherBlocklistCandidateApplications()` and `isSwitcherBlocked(_:)`;
- `SwitcherAssignmentRowsController.switcherAssignmentCandidateEntries(runningRecords:)`;
- `SwitcherBlocklistController.switcherBlocklistCandidateEntries()`.

Resolved and unresolved Parall siblings can still share target-app aliases such as a target bundle path, executable path, bundle identifier, or name. Consequently, a stored blocked/assigned identity that intersects one of those broad aliases can cause multiple sibling variants to be treated as matching and filtered together. This is less strict than `SwitcherModelBuilder.runningItem(forStoredID:)` and `switcherRunningRecord(forStoredID:runningRecords:)`, both of which accept an alias-only match only when exactly one running item or record matches.

The practical distinction is important: unique matching protects row construction and activation from arbitrarily selecting one sibling, but it does not currently protect all blocklist/assignment-related filtering from grouping siblings through a shared alias.

Unknown running apps that match no globally assigned ID are added to the first collection by `SwitcherModelBuilder`. This is why an unresolved variant can appear in Collection 1 in addition to, or instead of, its intended assignment.

## Relaunch and Activation

For a selected `SwitcherItem`, `SwitcherActivationController.activateSwitcherItem(_:)` first asks `switcherRunningApplication(for:)` for a current process. Matching again requires a direct identity or one unambiguous alias/path match. A matched process is activated; a running app with no visible normal window may receive a reopen Apple event when that setting is enabled.

If no process matches, `openSwitcherItem(_:)` uses the item's `launchURL`. `switcherLaunchURL(for:)` resolves that URL in this order:

1. Exact Parall shortcut bundle ID or bundle path.
2. Exactly one Parall alias match.
3. Existing filesystem path.
4. App found by bundle identifier through `NSWorkspace`.
5. Exactly one Parall display-name match.

This order makes a correctly persisted Parall shortcut ID launch the shortcut bundle itself. A PID fallback is first reduced to its `stableID`; if that identity describes the shared target and no unique shortcut alias or display name exists, SpaceSets cannot safely infer the original variant.

## Icons and Names

Names and icons follow the same distinction between resolved shortcuts and target processes:

- `SwitcherDiscoveryController` stores resolved Parall `displayName` and `bundlePath` overrides by PID in `SwitcherAppIdentityService`.
- `switcherAppName(for:)` prefers the PID override, then bundle filename, localized name, bundle ID, and executable name.
- `switcherItem(for:)` carries the resolved launch URL and icon path into `SwitcherItem`.
- `SwitcherIconSourceResolver.preferredPath(for:)` prefers `SwitcherItem.iconPath`, then its launch URL path, then an ID that is an existing path.
- `switcherIcon(for:)` loads the icon from that path before falling back to the running application's icon and finally the generic application icon.
- The settings assignment grid additionally checks current running aliases, exact Parall shortcut bundle ID/path, bundle-ID lookup, and filesystem path in `SwitcherAssignmentRowsController.switcherIcon(for:runningRecords:)`.

A wrong symbol is therefore usually evidence that shortcut resolution failed before the icon was chosen, or that a persisted ID no longer resolves uniquely to its shortcut bundle.

## Window and Space Identity

```mermaid
flowchart TD
    Item["SwitcherItem.application<br/>NSRunningApplication"]
    PID["application.processIdentifier"]
    Managed["HammerspoonSpaces<br/>windowsForSpace for managed Spaces"]
    CG["CGWindowListCopyWindowInfo<br/>all non-desktop windows"]
    Filter["SwitcherPlacementService.isSwitcherWindow<br/>layer 0 + owner PID + visible size/alpha"]
    IDs["Unique WindowID values"]
    WindowSpaces["HammerspoonSpaces.windowSpaces(WindowID)"]
    Location["SpaceID -> display ID and desktop number"]
    Placement["Collection placement / unexpected-app labels"]

    Item --> PID
    Managed --> Filter
    CG --> Filter
    PID --> Filter
    Filter --> IDs
    IDs --> WindowSpaces
    WindowSpaces --> Location
    Location --> Placement
```

Application identity and window identity meet only at the owner PID. `SwitcherPlacementService.windowDiscovery(for:context:)` combines window IDs reported by managed Spaces with Core Graphics window descriptions. `isSwitcherWindow(_:ownedBy:)` accepts normal layer-zero windows owned by the selected `NSRunningApplication.processIdentifier`, with visible alpha and meaningful dimensions.

Individual windows of the same process are distinguished by `WindowID`. Their native Spaces come from `HammerspoonSpaces.windowSpaces(_:)`; SpaceSets maps those `SpaceID` values back to display IDs and desktop numbers. `SwitcherUnexpectedAppsController` caches known Space IDs by PID while building unexpected-placement rows, but its rendered item deduplication remains process-based through `SwitcherItem.dedupeKey`.

Consequences:

- Multiple windows from one process can occupy different Spaces, but normally appear as one app-switcher item.
- Multiple app processes can have similar names or bundle identities and still have separate windows because owner PIDs differ.
- PID correctly joins a current app process to its current windows, but is not a persistent app-variant identifier.

## Practical Invariants

The current implementation depends on these invariants:

1. Persist a Parall shortcut bundle ID/path whenever it can be resolved; do not treat a PID runtime ID as a durable variant identity.
2. For row construction and activation, choose an alias match only when exactly one record or shortcut matches.
3. Use PID for current process/window ownership and deduplication, never for cross-restart identity.
4. Keep raw process environments ephemeral. Only sanitized shortcut bundle IDs are cached.
5. Prefer shortcut bundle paths for names, icons, and launch URLs once a Parall shortcut has been resolved.
6. Treat an unresolved Parall process as ambiguous rather than silently assigning it to one sibling shortcut.
7. Treat the broad-alias `switcherRecord` predicate as a known exception to the uniqueness rule until its filtering call sites are consolidated.
