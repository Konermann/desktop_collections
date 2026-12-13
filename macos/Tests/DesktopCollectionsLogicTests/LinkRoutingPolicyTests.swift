import Foundation

func testLinkRoutingUsesAssignedBrowserWhenPreferredFamilyIsUnassigned() throws {
    let candidates = [
        browserCandidate("chrome-work", "Chrome Work", family: "chrome", source: .assignedCollection),
        browserCandidate("firefox", "Firefox", family: "firefox", source: .fallback)
    ]

    let selected = LinkRoutingPolicy.preferredCandidate(from: candidates, preferredFamily: "firefox")
    try expect(selected?.reference.id == "chrome-work", "an assigned browser should keep links in the collection when the preferred family is unavailable there")
}

func testRoutedApplicationPathPolicyVerifiesBundleIdentity() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsBundleIdentityTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let expectedURL = try makeTestApplicationBundle(
        at: root.appendingPathComponent("Expected.app"),
        identifier: "com.example.expected"
    )
    let replacementURL = try makeTestApplicationBundle(
        at: root.appendingPathComponent("Replacement.app"),
        identifier: "com.example.replacement"
    )

    try expect(
        RoutedApplicationPathPolicy.matches(
            referenceID: "com.example.expected",
            applicationURL: expectedURL
        ),
        "a stored bundle path should remain valid while its bundle identity matches"
    )
    try expect(
        !RoutedApplicationPathPolicy.matches(
            referenceID: "com.example.expected",
            applicationURL: replacementURL
        ),
        "a replacement app at a stored path must not inherit the previous allowlisted identity"
    )
    try expect(
        !RoutedApplicationPathPolicy.matches(
            referenceID: expectedURL.path,
            applicationURL: expectedURL
        ),
        "a bundle path without an expected bundle identity must not authorize a replaceable app"
    )
    try expect(
        !RoutedApplicationPathPolicy.matches(
            referenceID: "__desktopcollections_runtime_pid__:42:\(expectedURL.path)",
            applicationURL: expectedURL
        ),
        "a runtime path identity must not bypass bundle identity verification"
    )
    try expect(
        RoutedApplicationPathPolicy.canonicalReferenceID(
            for: expectedURL,
            fallbackID: expectedURL.path
        ) == "com.example.expected",
        "new routed references should persist a bundle identity instead of the switcher's path identity"
    )

    _ = try makeTestApplicationBundle(
        at: expectedURL,
        identifier: "com.example.replacement"
    )
    try expect(
        !RoutedApplicationPathPolicy.matches(
            referenceID: "com.example.expected",
            applicationURL: expectedURL
        ),
        "replacing an app in place must not inherit the bundle identity persisted for the original"
    )
}

private func makeTestApplicationBundle(at url: URL, identifier: String) throws -> URL {
    let contentsURL = url.appendingPathComponent("Contents", isDirectory: true)
    try FileManager.default.createDirectory(at: contentsURL, withIntermediateDirectories: true)
    let plist: [String: Any] = [
        "CFBundleIdentifier": identifier,
        "CFBundleName": url.deletingPathExtension().lastPathComponent,
        "CFBundlePackageType": "APPL"
    ]
    let data = try PropertyListSerialization.data(
        fromPropertyList: plist,
        format: .xml,
        options: 0
    )
    try data.write(to: contentsURL.appendingPathComponent("Info.plist"), options: .atomic)
    return url.standardizedFileURL
}

func testLinkRoutingPrefersAssignedFamilyVariant() throws {
    let candidates = [
        browserCandidate("firefox", "Firefox", family: "firefox", source: .fallback),
        browserCandidate("firefox-running", "Firefox 2", family: "firefox", source: .available),
        browserCandidate("firefox-work", "Firefox 4", family: "firefox", source: .assignedCollection)
    ]

    let selected = LinkRoutingPolicy.preferredCandidate(from: candidates, preferredFamily: "firefox")
    try expect(selected?.reference.id == "firefox-work", "an assigned variant should win within the preferred family")
}

func testLinkRoutingFallbackIsDeterministic() throws {
    let candidates = [
        browserCandidate("z-browser", "Zulu", family: "zulu", source: .available),
        browserCandidate("a-browser", "Alpha", family: "alpha", source: .available)
    ]

    let selected = LinkRoutingPolicy.preferredCandidate(from: candidates, preferredFamily: nil)
    try expect(selected?.reference.id == "a-browser", "equally available browsers should use deterministic name ordering")
}

func testLinkRoutingCanRequirePreferredBrowserFamily() throws {
    let candidates = [
        browserCandidate("chrome-work", "Chrome Work", family: "chrome", source: .assignedCollection),
        browserCandidate("firefox", "Firefox", family: "firefox", source: .fallback)
    ]

    let selected = LinkRoutingPolicy.preferredCandidate(
        from: candidates,
        preferredFamily: "firefox",
        useAnyAssignedBrowserFallback: false
    )
    try expect(selected?.reference.id == "firefox", "disabling assigned-browser fallback should keep the selected browser family")
}

func testBrowserFamilyClassification() throws {
    try expect(
        BrowserFamilyClassifier.family(
            identifiers: ["local.parall.firefox-work", "org.mozilla.firefox"],
            name: "Firefox 4"
        ) == "firefox",
        "Parall Firefox variants should share the Firefox family"
    )
    try expect(
        BrowserFamilyClassifier.family(
            identifiers: ["com.google.Chrome"],
            name: "Google Chrome"
        ) == "chrome",
        "Chrome should have a stable family"
    )
    try expect(
        BrowserFamilyClassifier.knownFamily(
            identifiers: ["com.example.search"],
            name: "Search Browser"
        ) == nil,
        "short family markers should match complete tokens rather than substrings"
    )
    try expect(
        BrowserFamilyClassifier.knownFamily(
            identifiers: ["company.thebrowser.browser"],
            name: "Arc"
        ) == "arc",
        "Arc should still match its exact name and bundle identity"
    )
    try expect(
        BrowserFamilyClassifier.knownFamily(
            identifiers: ["com.example.citizen"],
            name: "Citizen Browser"
        ) == nil,
        "multi-token browser markers should not match suffixes inside a larger word"
    )
    try expect(
        BrowserFamilyClassifier.knownFamily(
            identifiers: ["com.example.cooperative"],
            name: "Cooperative Browser"
        ) == nil,
        "browser family names should match complete tokens rather than substrings"
    )
}

func testBrowserApplicationClassifierRejectsChromeWebApps() throws {
    let isWebApp = BrowserApplicationClassifier.isStandaloneWebApp(
        bundleIdentifier: "com.google.Chrome.app.cadlkienfkclaiaibeoongdcgmdikeeg",
        infoKeys: ["CrAppModeShortcutID", "CrAppModeShortcutURL", "CrAppModeUserDataDir"]
    )

    try expect(isWebApp, "Chrome app-mode shortcuts must be classified as standalone web apps")
    try expect(
        !BrowserApplicationClassifier.isBrowserCandidate(
            isStandaloneWebApp: isWebApp,
            supportsWebLinks: true,
            targetSupportsWebLinks: false
        ),
        "standalone web apps must never become link-routing browser candidates"
    )
}

func testBrowserApplicationClassifierAcceptsFullAndParallBrowsers() throws {
    try expect(
        BrowserApplicationClassifier.isBrowserCandidate(
            isStandaloneWebApp: false,
            supportsWebLinks: true,
            targetSupportsWebLinks: false
        ),
        "a full browser that handles web links should remain eligible"
    )
    try expect(
        BrowserApplicationClassifier.isBrowserCandidate(
            isStandaloneWebApp: false,
            supportsWebLinks: false,
            targetSupportsWebLinks: true
        ),
        "a Parall shortcut targeting a full browser should remain eligible"
    )
}

func testLinkRoutingUsesRunningProcessBeforeLaunching() throws {
    try expect(
        LinkRoutingPolicy.openStrategy(hasRunningApplication: true) == .runningProcess,
        "an existing browser process should receive the URL without another launch"
    )
    try expect(
        LinkRoutingPolicy.openStrategy(hasRunningApplication: false) == .launchApplication,
        "a stopped browser should be launched"
    )
}

func testLinkRoutingOnlyChangesMissingDefaultHandlerSchemes() throws {
    let target = "io.github.konermann.desktopcollections"
    try expect(
        LinkRoutingPolicy.nextDefaultHandlerScheme(
            in: ["http", "https"],
            targetBundleIdentifier: target,
            currentBundleIdentifiers: ["http": target, "https": target]
        ) == nil,
        "a successful HTTP request that updated both web schemes must not trigger a redundant HTTPS request"
    )
    try expect(
        LinkRoutingPolicy.nextDefaultHandlerScheme(
            in: ["http", "https"],
            targetBundleIdentifier: target,
            currentBundleIdentifiers: ["http": target, "https": "org.mozilla.firefox"]
        ) == "https",
        "a genuinely missing HTTPS association should still be repaired"
    )
}

func testURLHandlerChangeStateSerializesUpdates() throws {
    var state = URLHandlerChangeState()
    try expect(state.canBeginChange, "an idle handler should accept a change")
    try expect(state.begin(routingEnabled: true), "the first handler change should begin")
    try expect(!state.canBeginChange, "a pending handler change should block another change")
    try expect(!state.begin(routingEnabled: false), "a second handler change must not replace pending state")
    try expect(
        state.pendingControlState(enablingStatus: "Enabling", disablingStatus: "Disabling") ==
            LinkRoutingControlState(isActive: true, canChange: false, statusText: "Enabling"),
        "pending enable state should drive the shared control presentation"
    )

    state.finish()
    try expect(state.canBeginChange, "finishing a handler change should unlock the state machine")
    try expect(
        state.pendingControlState(enablingStatus: "Enabling", disablingStatus: "Disabling") == nil,
        "finished handler changes should not override verified control state"
    )
}

func testCollectionWindowActions() throws {
    try expect(
        CollectionWindowPolicy.action(
            isEnabled: false,
            hasRunningApplication: true,
            windowPresence: .absent,
            hasVisibleWindow: true,
            context: .appSwitcher
        ) == .standardApplication,
        "the existing browser mode should keep normal app activation"
    )
    try expect(
        CollectionWindowPolicy.action(
            isEnabled: true,
            hasRunningApplication: false,
            windowPresence: .absent,
            hasVisibleWindow: false,
            context: .appSwitcher
        ) == .launchApplication,
        "a stopped shared browser should launch once"
    )
    try expect(
        CollectionWindowPolicy.action(
            isEnabled: true,
            hasRunningApplication: true,
            windowPresence: .absent,
            hasVisibleWindow: true,
            context: .appSwitcher
        ) == .createWindow,
        "an app absent from the selected collection should create a collection window even when another window is visible"
    )
    try expect(
        CollectionWindowPolicy.action(
            isEnabled: true,
            hasRunningApplication: true,
            windowPresence: .absent,
            hasVisibleWindow: false,
            context: .appSwitcher
        ) == .createWindow,
        "a shared browser should create a window only when no browser window is visible"
    )
    try expect(
        CollectionWindowPolicy.action(
            isEnabled: true,
            hasRunningApplication: true,
            windowPresence: .present,
            hasVisibleWindow: true,
            context: .appSwitcher
        ) == .reuseWindow,
        "a browser window already on the collection should be reused"
    )
    try expect(
        CollectionWindowPolicy.action(
            isEnabled: true,
            hasRunningApplication: true,
            windowPresence: .absent,
            hasVisibleWindow: true,
            context: .linkRouting
        ) == .reuseWindow,
        "link routing should retain its visible-window fallback"
    )
    try expect(
        CollectionWindowPolicy.continuesAfterConfigurationTimeout(.launchApplication),
        "a failed collection transition must not block a cold app launch"
    )
    try expect(
        CollectionWindowPolicy.continuesAfterConfigurationTimeout(.reuseWindow),
        "a failed collection transition must not block focusing a running app"
    )
    try expect(
        CollectionWindowPolicy.continuesAfterConfigurationTimeout(.createWindow),
        "a failed collection transition must not suppress verified per-collection window creation"
    )
    try expect(
        !CollectionWindowPolicy.continuesAfterConfigurationTimeout(.standardApplication),
        "standard app activation should not enter the collection-window fallback"
    )

    let visibleWrongCollection: Set<WindowID> = [4]
    try expect(
        CollectionWindowPolicy.preferredVisibleWindowIDs(
            visibleWindowIDs: visibleWrongCollection,
            collectionWindowIDs: [1, 2, 3]
        ) == visibleWrongCollection,
        "a visible window on a mismatched desktop should beat creating a new window"
    )
    try expect(
        CollectionWindowPolicy.preferredVisibleWindowIDs(
            visibleWindowIDs: [2, 4],
            collectionWindowIDs: [1, 2, 3]
        ) == [2],
        "a visible window in the selected collection should beat another visible browser window"
    )
}

func testCollectionWindowShortcuts() throws {
    try expect(
        CollectionWindowPolicy.newWindowShortcut(
            bundleIdentifier: "com.microsoft.VSCode",
            appName: "Visual Studio Code"
        ) == .commandShiftN,
        "Visual Studio Code should use Command+Shift+N for a new window"
    )
    try expect(
        CollectionWindowPolicy.newWindowShortcut(
            bundleIdentifier: "org.mozilla.firefox",
            appName: "Firefox"
        ) == .commandN,
        "Firefox should use Command+N for a new window"
    )
    try expect(
        CollectionWindowPolicy.newWindowShortcut(
            bundleIdentifier: "com.apple.finder",
            appName: "Finder"
        ) == .commandN,
        "Finder should use Command+N for a new window"
    )
}

func testCollectionWindowPlacementIsInformational() throws {
    let misplaced = SwitcherAppPlacementStatus(
        isMisplaced: true,
        note: "M1 D1\n-> M1 D2",
        detail: "Firefox is on M1 D1; expected M1 D2."
    )
    let status = CollectionWindowPolicy.placementStatus(
        from: misplaced,
        appName: "Firefox",
        collectionName: "Work"
    )

    try expect(!status.isMisplaced, "window-per-collection apps on another desktop should not be marked red")
    try expect(status.note == "Running", "the note should stay compact")
    try expect(status.detail.contains("M1 D1"), "the tooltip detail should retain the current desktop")
    try expect(status.detail.contains("not in Work"), "the detail should explain that the current collection has no window")
}

private func browserCandidate(
    _ id: String,
    _ name: String,
    family: String,
    source: LinkBrowserCandidateSource
) -> LinkBrowserCandidate {
    LinkBrowserCandidate(
        reference: LinkBrowserReference(id: id, name: name, bundlePath: nil),
        family: family,
        source: source
    )
}
