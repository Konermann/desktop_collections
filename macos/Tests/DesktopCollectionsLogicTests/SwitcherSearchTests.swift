import Foundation

func testSwitcherSearchIncludesEverywhereApps() throws {
    let results = SwitcherSearchEngine.results(
        query: "ch",
        collectionItems: [item("safari", "Safari"), item("calendar", "Calendar")],
        everywhereItems: [item("chatgpt", "ChatGPT")]
    )

    try expect(results.map(\.name) == ["ChatGPT"], "search should match Everywhere apps outside the current row")
}

func testSwitcherSearchIncludesSearchOnlyAppsOnlyForTypedQueries() throws {
    var searchOnly = item("terminal", "Terminal")
    searchOnly.collectionRole = .searchOnly

    let idleResults = SwitcherSearchEngine.results(
        query: "",
        collectionItems: [item("safari", "Safari")],
        everywhereItems: [],
        searchOnlyItems: [searchOnly]
    )
    let searchResults = SwitcherSearchEngine.results(
        query: "term",
        collectionItems: [item("safari", "Safari")],
        everywhereItems: [],
        searchOnlyItems: [searchOnly]
    )

    try expect(idleResults.map(\.name) == ["Safari"], "Search Only apps should stay hidden without a query")
    try expect(searchResults.map(\.name) == ["Terminal"], "typed search should include Search Only apps")
    try expect(searchResults[0].collectionRole == .searchOnly, "search results should preserve the Search Only accent role")
}

func testSwitcherSearchPrefersExplicitCollectionCopyOverSearchOnlyCopy() throws {
    let assigned = item("terminal", "Terminal")
    var searchOnly = assigned
    searchOnly.collectionRole = .searchOnly

    let results = SwitcherSearchEngine.results(
        query: "term",
        collectionItems: [assigned],
        everywhereItems: [],
        searchOnlyItems: [searchOnly]
    )

    try expect(results.count == 1, "an app assigned both places should appear once")
    try expect(results[0].collectionRole == .assigned, "the explicit current-collection copy should keep normal styling")
}

func testSwitcherSearchRanksPrefixesAndDeduplicates() throws {
    let shared = item("code", "Visual Studio Code")
    let results = SwitcherSearchEngine.results(
        query: "code",
        collectionItems: [item("encode", "Encode"), shared],
        everywhereItems: [shared, item("runner", "Code Runner")]
    )

    try expect(results.map(\.name) == ["Code Runner", "Visual Studio Code", "Encode"], "search should rank prefixes before word-prefix and substring matches")
    try expect(results.filter { $0.id == "code" }.count == 1, "search should deduplicate apps shared by both sources")
}

func testSwitcherSearchAcrossCollectionsPrefersCurrentCopy() throws {
    let currentConfiguration = DesktopConfiguration(id: UUID(), name: "Current", assignments: [:])
    let remoteConfiguration = DesktopConfiguration(id: UUID(), name: "Remote", assignments: [:])
    var currentShared = item("code", "Visual Studio Code")
    currentShared.collectionRole = .unexpectedlyPresent
    let otherShared = item("code", "Visual Studio Code")
    let remote = item("chat", "ChatGPT")
    let rows = [
        SwitcherCollectionRow(
            configurationIndex: 0,
            configuration: currentConfiguration,
            items: [currentShared]
        ),
        SwitcherCollectionRow(
            configurationIndex: 1,
            configuration: remoteConfiguration,
            items: [otherShared, remote]
        )
    ]

    let results = SwitcherSearchEngine.results(
        query: "c",
        collectionItems: [currentShared],
        everywhereItems: [],
        additionalItems: SwitcherSearchEngine.additionalItems(
            from: rows,
            excluding: currentConfiguration.id
        )
    )

    try expect(results.map(\.id) == ["chat", "code"], "all-collection search should include remote apps and deduplicate shared apps")
    try expect(
        results.first(where: { $0.id == "code" })?.collectionRole == .unexpectedlyPresent,
        "the current-row copy should win so its placement color and activation context are preserved"
    )
    try expect(
        results.first(where: { $0.id == "code" })?.searchTargetConfigurationID == nil,
        "a shared current-row match should remain targeted at the current collection"
    )
    guard let remoteResult = results.first(where: { $0.id == "chat" }) else {
        throw TestFailure(description: "expected the remote search result")
    }
    try expect(
        remoteResult.searchTargetConfigurationID == remoteConfiguration.id,
        "a remote result should retain its owning collection"
    )
    try expect(
        SwitcherSearchEngine.activationCollectionIndex(for: remoteResult, rows: rows, fallback: 0) == 1,
        "confirming a remote result should activate its owning collection"
    )

    let rebasedResults = SwitcherSearchEngine.results(
        query: "c",
        collectionItems: rows[1].items,
        everywhereItems: [],
        additionalItems: SwitcherSearchEngine.additionalItems(
            from: rows,
            excluding: remoteConfiguration.id
        )
    )
    guard let rebasedIndex = SwitcherSearchEngine.matchingItemIndex(
        for: remoteResult,
        in: rebasedResults
    ) else {
        throw TestFailure(description: "expected to find the remote result in its owning collection")
    }
    try expect(
        rebasedResults[rebasedIndex].searchTargetConfigurationID == nil,
        "rebasing should select the collection's normal item so activation uses the standard path"
    )
}
