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
