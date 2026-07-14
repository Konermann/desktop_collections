import Foundation

func testLinkRoutingUsesAssignedBrowserWhenPreferredFamilyIsUnassigned() throws {
    let candidates = [
        browserCandidate("chrome-work", "Chrome Work", family: "chrome", source: .assignedCollection),
        browserCandidate("firefox", "Firefox", family: "firefox", source: .fallback)
    ]

    let selected = LinkRoutingPolicy.preferredCandidate(from: candidates, preferredFamily: "firefox")
    try expect(selected?.reference.id == "chrome-work", "an assigned browser should keep links in the collection when the preferred family is unavailable there")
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
        browserCandidate("a-browser", "Alpha", family: "alpha", source: .available),
        browserCandidate("shared", "Shared", family: "shared", source: .everyCollection)
    ]

    let selected = LinkRoutingPolicy.preferredCandidate(from: candidates, preferredFamily: nil)
    try expect(selected?.reference.id == "shared", "intentional Every Collection assignment should beat other available browsers")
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

func testCollectionBrowserWindowActions() throws {
    try expect(
        CollectionBrowserWindowPolicy.action(
            mode: .separateApplications,
            hasRunningApplication: true,
            windowPresence: .absent,
            hasVisibleWindow: true
        ) == .standardApplication,
        "the existing browser mode should keep normal app activation"
    )
    try expect(
        CollectionBrowserWindowPolicy.action(
            mode: .collectionWindows,
            hasRunningApplication: false,
            windowPresence: .absent,
            hasVisibleWindow: false
        ) == .launchApplication,
        "a stopped shared browser should launch once"
    )
    try expect(
        CollectionBrowserWindowPolicy.action(
            mode: .collectionWindows,
            hasRunningApplication: true,
            windowPresence: .absent,
            hasVisibleWindow: true
        ) == .createWindow,
        "a running shared browser without a collection window should create one"
    )
    try expect(
        CollectionBrowserWindowPolicy.action(
            mode: .collectionWindows,
            hasRunningApplication: true,
            windowPresence: .present,
            hasVisibleWindow: true
        ) == .reuseWindow,
        "a browser window already on the collection should be reused"
    )
}

func testCollectionBrowserNewWindowArguments() throws {
    let first = URL(string: "https://example.com/one")!
    let second = URL(string: "https://example.com/two")!
    try expect(
        CollectionBrowserWindowPolicy.newWindowArguments(
            family: "chrome",
            urls: [first, second]
        ) == ["--new-window", first.absoluteString, second.absoluteString],
        "Chromium browsers should receive URLs in one new-window command"
    )
    try expect(
        CollectionBrowserWindowPolicy.newWindowArguments(
            family: "firefox",
            urls: [first, second]
        ) == ["-new-window", first.absoluteString, "-new-tab", second.absoluteString],
        "Firefox browsers should create one window and place remaining URLs in tabs"
    )
    try expect(
        CollectionBrowserWindowPolicy.newWindowArguments(
            family: "safari",
            urls: [first]
        ) == nil,
        "unsupported browser command lines should use the generic new-window fallback"
    )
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
