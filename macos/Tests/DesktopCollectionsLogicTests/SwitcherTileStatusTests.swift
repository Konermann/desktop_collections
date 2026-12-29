import Foundation

private let work = UUID()
private let study = UUID()
private let personal = UUID()
private let music = UUID()

/// Two displays with one desktop per collection. Nobody uses desktops 5 and 6 of the first display.
private let formatter = SwitcherPlacementStatusFormatter(
    displays: [
        .init(name: "Built-in Display", spaceIDs: [1: 11, 2: 12, 3: 13, 4: 14, 5: 15, 6: 16]),
        .init(name: "Studio Display", spaceIDs: [7: 21, 8: 22, 9: 23, 10: 24])
    ],
    collections: [
        .init(id: work, name: "Work", spaceIDs: [11, 21]),
        .init(id: study, name: "Study", spaceIDs: [12, 22]),
        .init(id: personal, name: "Personal", spaceIDs: [13, 23]),
        .init(id: music, name: "Music", spaceIDs: [14, 24])
    ]
)

func testPlacementNotesNameCollections() throws {
    let cases: [(windows: [Set<SpaceID>], note: String, mark: SwitcherAppPlacementStatus.Mark)] = [
        ([], "No window", .none),
        ([[11]], "Desktop 1", .none),
        ([[21], [11], [11]], "Desktops 1 and 7", .none),
        ([[12], [11]], "Desktop 1", .none),
        ([[12]], "In Study", .red),
        ([[23], [12]], "In Study, Personal", .red),
        ([[13], [12], [24]], "In 3 collections", .red),
        ([[15]], "On desktop 5", .red),
        ([[16], [15]], "On desktops 5 and 6", .red),
        // A window that is also in a collection is easier to find there.
        ([[15], [12]], "In Study", .red),
        // Full screen, without a desktop that it came from.
        ([[99]], "On another desktop", .red),
        ([[11, 12, 13, 14, 15, 16]], "All desktops", .none),
        ([[12], [21, 22, 23, 24]], "All desktops", .none)
    ]
    for (windows, note, mark) in cases {
        let status = formatter.status(windows: windows, isComplete: true, in: work)
        try expect(status.note == note, "\(windows) should be \"\(note)\", not \"\(status.note)\"")
        try expect(status.mark == mark, "\(windows) should be \(mark), not \(status.mark)")
        try expect(status.isOnAllDesktops == (note == "All desktops"), "only a window on all desktops counts as one")
    }
    try expect(
        formatter.status(windows: [], isComplete: false, in: work).note == "Desktop unknown",
        "without an answer of macOS, the app may still have windows"
    )
    try expect(
        SwitcherPlacementStatusFormatter().status(windows: [[11]], isComplete: true, in: work).note == "Desktop unknown",
        "without the list of desktops, nothing is in the wrong place"
    )
    let single = SwitcherPlacementStatusFormatter(
        displays: [.init(name: "Display", spaceIDs: [1: 11])],
        collections: [.init(id: work, name: "Work", spaceIDs: [11])]
    )
    try expect(
        single.status(windows: [[11]], isComplete: true, in: work).note == "Desktop 1",
        "the only desktop is not \"all desktops\""
    )
}

func testPlacementDetailsNameDesktopsAndDisplays() throws {
    var named = formatter
    named.desktopNames = ["2": "Coding"]
    func detail(_ windows: [Set<SpaceID>], _ formatter: SwitcherPlacementStatusFormatter) -> String {
        formatter.status(windows: windows, isComplete: true, in: work).detail
    }
    try expect(detail([], named).isEmpty, "an app without a window is nowhere")
    try expect(detail([[12]], named) == "On Desktop 2 (Coding) · Built-in Display.", "names help to find a window")
    try expect(
        detail([[21], [11]], named) == "On Desktop 1 · Built-in Display, Desktop 7 · Studio Display.",
        "the order of displays and desktops is easier to read"
    )
    try expect(
        detail([[11], [12], [13], [21], [22]], formatter).hasSuffix("Desktop 3 · Built-in Display and 2 more."),
        "a long list ends early"
    )
    try expect(
        detail([[11, 12, 13, 14, 15, 16], [12]], named) == "On all desktops · Built-in Display.",
        "a window on all desktops is also on the others"
    )
    try expect(detail([[99]], named) == "On another desktop.", "a desktop without a number has no name")
    named.displays.removeLast()
    try expect(detail([[12]], named) == "On Desktop 2 (Coding).", "the only display needs no name")
}

func testTilesSayWhyAnAppIsThere() throws {
    typealias Status = SwitcherAppPlacementStatus
    let row = SwitcherCollectionRow(
        configurationIndex: 0, configuration: DesktopConfiguration(id: work, name: "Work", assignments: [:]), items: []
    )
    var quickAccess = row
    quickAccess.kind = .quickAccess
    let here = formatter.status(windows: [[11]], isComplete: true, in: work)
    let elsewhere = formatter.status(windows: [[12]], isComplete: true, in: work)
    let everywhere = formatter.status(windows: [[11, 12, 13, 14, 15, 16]], isComplete: true, in: work)

    func tile(
        _ role: SwitcherItemCollectionRole,
        _ windows: Status?,
        in row: SwitcherCollectionRow = row,
        opensWindows: Bool = false,
        change: (inout SwitcherItem) -> Void = { _ in }
    ) -> Status {
        var item = SwitcherItem(
            id: "code", name: "Code", application: nil, launchURL: URL(fileURLWithPath: "/Code.app"), iconPath: nil
        )
        item.collectionRole = role
        change(&item)
        return SwitcherTileStatus.status(for: item, in: row, windows: windows, opensWindowPerCollection: opensWindows)
    }
    func check(_ status: Status, _ note: String, _ mark: Status.Mark, _ reason: String) throws {
        try expect(status.note == note && status.mark == mark, "\(reason), not \"\(status.note)\" in \(status.mark)")
    }

    try check(tile(.assigned, nil), "Not running", .none, "an app that is not running has no place")
    try check(tile(.assigned, nil) { $0.launchURL = nil }, "Unavailable", .none, "an app that is gone cannot start")
    try check(tile(.assigned, here), "Desktop 1", .none, "an app in its place needs no color")
    try check(tile(.assigned, elsewhere), "In Study", .red, "red says where the app is")

    let guest: (inout SwitcherItem) -> Void = { $0.homeCollections = ["Study", "Personal"] }
    try check(tile(.unexpectedlyPresent, here, change: guest), "From Study, Personal", .green, "green says where it belongs")
    try check(tile(.unexpectedlyPresent, here), "Not sorted yet", .green, "a guest without a home belongs nowhere yet")
    try check(tile(.unsorted, elsewhere), "In Study", .none, "nobody has said that it belongs here")
    try check(tile(.unsorted, elsewhere, opensWindows: true), "Running", .none, "it can be used everywhere")
    try check(tile(.unexpectedlyPresent, everywhere, change: guest), "All desktops", .none, "it is at home everywhere")

    let openHere: (inout SwitcherItem) -> Void = { $0.openWindowConfigurationIDs = [work] }
    try check(tile(.searchOnly, here, change: openHere), "Only in search", .green, "the row shows it because of its window")
    try check(tile(.searchOnly, elsewhere), "In Study", .none, "it belongs to no collection, so nothing is wrong")

    let isOpen: (inout SwitcherItem) -> Void = { $0.showsEverywhereOpenWindowAccent = true }
    for (role, place) in [(SwitcherItemCollectionRole.assigned, quickAccess), (.everywhereMirror, row)] {
        try check(tile(role, elsewhere, in: place, change: isOpen), "Running", .blue, "blue is for Quick Access")
    }
    try check(tile(.assigned, elsewhere, in: quickAccess), "Quick Access", .none, "a hidden window does not count")
    try check(tile(.assigned, nil, in: quickAccess), "Quick Access", .none, "Quick Access also starts apps")
    try check(tile(.searchOnly, nil, in: quickAccess), "Not running", .none, "a search there also finds other apps")
    try check(tile(.everywhereMirror, elsewhere), "Running", .none, "Quick Access apps are never in the wrong place")

    let browser = tile(.assigned, elsewhere, opensWindows: true)
    try check(browser, "Running", .none, "an app with own windows can be used in every collection")
    try expect(
        browser.detail == "On Desktop 2 · Built-in Display. Choosing it opens a window here.",
        "nobody should be surprised by a new window: \(browser.detail)"
    )
    try expect(
        !tile(.assigned, here, opensWindows: true).detail.contains("opens"),
        "an app with a window here opens no other one"
    )
}

func testSearchResultFromAnotherCollectionNamesItsCollection() throws {
    let workRow = SwitcherCollectionRow(
        configurationIndex: 0, configuration: DesktopConfiguration(id: work, name: "Work", assignments: [:]), items: []
    )
    let studyRow = SwitcherCollectionRow(
        configurationIndex: 1,
        configuration: DesktopConfiguration(id: study, name: "Study", assignments: [:]),
        items: [item("firefox", "Firefox")]
    )
    let remote = SwitcherSearchEngine.additionalItems(from: [workRow, studyRow], excluding: work)
    try expect(remote.map(\.searchTargetConfigurationID) == [study], "remote results should remember their collection")

    for (windows, detail) in [
        ([[12]], "In Study. On Desktop 2 · Built-in Display."), ([[11]], "In Study. On Desktop 1 · Built-in Display."),
        ([], "In Study.")
    ] as [([Set<SpaceID>], String)] {
        let status = SwitcherTileStatus.status(
            for: remote[0],
            in: workRow,
            windows: formatter.status(windows: windows, isComplete: true, in: study),
            searchTarget: "Study"
        )
        try expect(status.note == "Switch to Study" && status.mark == .red, "choosing it leaves the current collection")
        try expect(status.detail == detail, "\"\(status.detail)\" should be \"\(detail)\"")
    }
}
