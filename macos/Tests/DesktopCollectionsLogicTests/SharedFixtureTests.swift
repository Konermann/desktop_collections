import Foundation

// Runs the test vectors in shared/fixtures, which the Linux app has to pass as well.

private struct LinkFixture: Decodable {
    struct WebCase: Decodable {
        var name: String
        var url: String
        var expectValid: Bool
    }

    struct EditorCase: Decodable {
        var name: String
        var url: String
        var sanitize: Bool
        var expectValid: Bool
        var expectedScheme: String?
    }

    struct EditorTargetCase: Decodable {
        var name: String
        var url: String
        var collectionEditor: Set<String>
        var otherEditor: Set<String>
        var expected: String
    }

    struct AppLinkCase: Decodable {
        var name: String
        var routeId: String
        var query: String
        var sanitize: Bool
        var expectValid: Bool
        var declaredSchemes: [String]?
    }

    var webCases: [WebCase]
    var editorCases: [EditorCase]
    var editorTargetCases: [EditorTargetCase]
    var appLinkCases: [AppLinkCase]
}

private struct SearchFixture: Decodable {
    struct Case: Decodable {
        var name: String
        var query: String
        var candidates: [String]
        var expectedOrder: [String]
    }

    var cases: [Case]
}

private struct LayoutFixture: Decodable {
    struct Unsorted: Decodable {
        var beside: Bool
        var columns: Int
        var width: Double
    }

    struct Expected: Decodable {
        var panel: [Double]
        var columns: Int
        var icon: Double
        var tile: [Double]
        var smallTile: [Double]
        var unsorted: Unsorted?
    }

    struct Case: Decodable {
        var name: String
        var screen: [Double]
        var rows: [Int]
        var current: Int
        /// Running apps without a place.
        var unsorted: Int?
        var fit: Bool
        var fitRange: [Double]
        var usageRange: [Double]
        var expected: Expected
    }

    var cases: [Case]
}

func fixture<Value: Decodable>(_ name: String, as type: Value.Type) throws -> Value {
    var folder = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 {
        folder.deleteLastPathComponent()
    }
    let data = try Data(contentsOf: folder.appendingPathComponent("shared/fixtures/\(name)"))
    return try JSONDecoder().decode(type, from: data)
}

private func succeeds(_ body: () throws -> Void) -> Bool {
    do {
        try body()
        return true
    } catch {
        return false
    }
}

private func editorCandidate(
    _ name: String,
    schemes: Set<String>,
    source: CodeEditorCandidateSource
) -> CodeEditorRoutingCandidate {
    CodeEditorRoutingCandidate(
        reference: RoutedApplicationReference(id: name, name: name, bundlePath: nil),
        schemes: schemes,
        source: source,
        hasCollectionWindow: false,
        isRunning: false
    )
}

func testSharedLinkFixtures() throws {
    let cases = try fixture("link-routing-cases.json", as: LinkFixture.self)
    for item in cases.webCases {
        let url = try require(URL(string: item.url), "\(item.name) should be a URL")
        try expect(succeeds { try IncomingLinkPolicy.validateBrowserURL(url) } == item.expectValid, item.name)
    }
    for item in cases.editorCases {
        let url = try require(URL(string: item.url), "\(item.name) should be a URL")
        let isValid = succeeds {
            try IncomingLinkPolicy.validateVSCodeURL(url, sanitizationEnabled: item.sanitize)
        }
        try expect(isValid == item.expectValid, item.name)
        if let scheme = item.expectedScheme {
            let rewritten = CodeEditorURLScheme.deliveryURL(for: url, editorSchemes: [scheme])
            try expect(rewritten?.scheme == scheme, item.name)
        }
    }
    for item in cases.editorTargetCases {
        let url = try require(URL(string: item.url), "\(item.name) should be a URL")
        let candidates = [
            editorCandidate("Other", schemes: item.otherEditor, source: .fallback),
            editorCandidate("Editor", schemes: item.collectionEditor, source: .assignedCollection)
        ]
        let editor = try require(CodeEditorRoutingPolicy.preferredCandidate(from: candidates, for: url), item.name)
        let address = CodeEditorURLScheme.deliveryURL(for: url, editorSchemes: editor.schemes)?.absoluteString
        try expect(address == item.expected, "\(item.name): got \(address ?? "nothing")")
    }
    for item in cases.appLinkCases {
        let url = try require(URL(string: "desktop-collections://open/\(item.routeId)\(item.query)"), item.name)
        let isValid = succeeds {
            let request = try IncomingLinkPolicy.parseDesktopCollectionsLink(url)
            try IncomingLinkPolicy.validateGenericPayload(
                request.payloadURL,
                declaredSchemes: Set(item.declaredSchemes ?? ["http", "https"]),
                sanitizationEnabled: item.sanitize
            )
        }
        try expect(isValid == item.expectValid, item.name)
    }
}

func testSharedSearchFixtures() throws {
    for searchCase in try fixture("search-ranking-cases.json", as: SearchFixture.self).cases {
        let results = SwitcherSearchEngine.results(
            query: searchCase.query,
            collectionItems: searchCase.candidates.map {
                SwitcherItem(id: $0, name: $0, application: nil, launchURL: nil, iconPath: nil)
            },
            everywhereItems: []
        )
        try expect(results.map(\.name) == searchCase.expectedOrder, searchCase.name)
    }
}

func testSharedLayoutFixtures() throws {
    for layoutCase in try fixture("switcher-layout-cases.json", as: LayoutFixture.self).cases {
        var rows = layoutCase.rows.map { layoutRow(itemCount: $0, name: "A") }
        rows[layoutCase.current].unsortedItems = layoutRow(itemCount: layoutCase.unsorted ?? 0, name: "B").items
        let metrics = SwitcherLayoutEngine(
            visibleFrame: NSRect(x: 0, y: 0, width: layoutCase.screen[0], height: layoutCase.screen[1]),
            displayedRows: rows.map { SwitcherLayoutRow(row: $0, role: "") },
            selectedRowID: rows[layoutCase.current].configuration.id,
            orderedDisplayIDs: ["m1"],
            fitsIconSizesToAvailableSpace: layoutCase.fit,
            fitToSpaceIconSizeRange: SwitcherIconSizeRange(
                minimum: layoutCase.fitRange[0],
                maximum: layoutCase.fitRange[1]
            ),
            usageIconSizeRange: SwitcherIconSizeRange(
                minimum: layoutCase.usageRange[0],
                maximum: layoutCase.usageRange[1]
            )
        ).metrics()
        let current = metrics.currentAppearance
        let small = metrics.neighborAppearance
        let expected = layoutCase.expected
        let sizes: [(CGFloat, Double)] = [
            (metrics.panelWidth, expected.panel[0]),
            (metrics.panelHeight, expected.panel[1]),
            (current.imageSize, expected.icon),
            (current.itemSize.width, expected.tile[0]),
            (current.itemSize.height, expected.tile[1]),
            (small.itemSize.width, expected.smallTile[0]),
            (small.itemSize.height, expected.smallTile[1])
        ]
        try expect(metrics.iconColumns == expected.columns, layoutCase.name)
        try expect(sizes.allSatisfy { abs(Double($0) - $1) < 0.1 }, "\(layoutCase.name): \(sizes)")

        let group = metrics.unsortedPlacement
        try expect(group?.isBeside == expected.unsorted?.beside, "\(layoutCase.name): the group is at the wrong side")
        if let group, let expected = expected.unsorted {
            let columns = current.grid.columns(in: group.groupWidth - 2 * group.padding)
            try expect(columns == expected.columns, "\(layoutCase.name): \(columns) in a line")
            try expect(abs(Double(group.groupWidth) - expected.width) < 0.1, "\(layoutCase.name): \(group.groupWidth)")
        }
    }
}

func testRejectedParameterNamesAreNotRepeated() throws {
    let route = UUID().uuidString
    let url = try require(
        URL(string: "desktop-collections://open/\(route)?https://internal.example/reset?token=SECRET"),
        "expected a URL with an unknown parameter"
    )
    do {
        _ = try IncomingLinkPolicy.parseDesktopCollectionsLink(url)
        try expect(false, "an unknown parameter should be rejected")
    } catch let error as IncomingLinkError {
        try expect(!(error.errorDescription ?? "").contains("internal"), "log and status text must not repeat the link")
    }
}
