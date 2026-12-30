import Foundation

private struct ActivityFixture: Decodable {
    struct Filter: Decodable {
        var span: String
        var collection: String?
        var app: String?
        var days: [Int]?
        var weekday: Int?
        var hour: Int?
    }

    struct Case: Decodable {
        var name: String
        var filter: Filter
        var total: Int
        var columns: [[String: Int]]
        var hours: [[Int]]
        var busiest: [Int]?
        var apps: [String: [String: Int]]
        var ways: [[Field]]
        var detailsStart: Int?
    }

    struct ColumnCase: Decodable {
        var name: String
        var first: Int
        var last: Int
        var firstWeekday: Int
        var count: Int
        var start: [Int]
        var end: [Int]
    }

    struct Line: Decodable {
        var text: String
        var event: [UInt64?]?
    }

    enum Field: Decodable {
        case number(Int)
        case name(String)
        case nothing

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                self = .nothing
            } else if let number = try? container.decode(Int.self) {
                self = .number(number)
            } else {
                self = .name(try container.decode(String.self))
            }
        }

        var number: Int {
            if case .number(let number) = self { number } else { 0 }
        }

        var name: String? {
            if case .name(let name) = self { name } else { nil }
        }
    }

    var today: Int
    var events: [[Field]]
    var countsByApp: [String: Int]
    var countsByDay: [String: Int]
    var total: Int
    var cases: [Case]
    var columnCases: [ColumnCase]
    var lines: [Line]
}

/// The names in the test cases, as the app would store them.
private func activityKey(_ name: String) -> ActivityKey {
    ActivityKey(identifier: name)!
}

func testActivityChartsPassTheSharedCases() throws {
    let fixture = try fixture("activity-cases.json", as: ActivityFixture.self)
    let today = fixture.today
    func place(_ app: String, _ collection: String?) -> ActivityEvent.Place {
        ActivityEvent.Place(app: activityKey(app), collection: collection.map(activityKey))
    }
    var history = ActivityHistory(total: fixture.total)
    history.events = fixture.events.map { event in
        ActivityEvent(
            hour: (today + event[0].number) * 24 + event[1].number,
            place: place(event[2].name ?? "", event[3].name),
            origin: event[4].name.map { place($0, event[5].name) }
        )
    }
    history.countsByApp = Dictionary(uniqueKeysWithValues: fixture.countsByApp.map { (activityKey($0.key), $0.value) })
    history.countsByDay = Dictionary(uniqueKeysWithValues: fixture.countsByDay.map { (today + Int($0.key)!, $0.value) })

    func counts(_ counts: [String: Int]) -> ActivitySummary.Counts {
        Dictionary(uniqueKeysWithValues: counts.map { ($0.key.isEmpty ? nil : activityKey($0.key), $0.value) })
    }
    for test in fixture.cases {
        var filter = ActivityFilter()
        filter.span = try require(["week": .week, "month": .month, "all": .all][test.filter.span], test.name)
        filter.collection = test.filter.collection.map(activityKey)
        filter.app = test.filter.app.map(activityKey)
        filter.days = test.filter.days.map { today + $0[0]...today + $0[1] }
        filter.weekday = test.filter.weekday
        filter.hour = test.filter.hour
        let summary = ActivitySummary(of: history, filter: filter, today: today)

        try expect(summary.total == test.total, "\(test.name): \(summary.total) in all")
        try expect(summary.columns.map(\.counts) == test.columns.map(counts), "\(test.name): days \(summary.columns)")
        var hours = Array(repeating: Array(repeating: 0, count: 24), count: 7)
        for hour in test.hours {
            hours[hour[0]][hour[1]] = hour[2]
        }
        try expect(summary.hours == hours, "\(test.name): hours \(summary.hours)")
        try expect(summary.busiest.map { [$0.weekday, $0.hour] } == test.busiest, "\(test.name): the busiest hour")
        let apps = Dictionary(uniqueKeysWithValues: summary.apps.map { ($0.key, $0.counts) })
        try expect(
            apps == Dictionary(uniqueKeysWithValues: test.apps.map { (activityKey($0.key), counts($0.value)) }),
            "\(test.name): apps \(summary.apps)"
        )
        try expect(summary.apps.map(\.total) == summary.apps.map(\.total).sorted(by: >), "\(test.name): most used apps first")
        let ways = Dictionary(uniqueKeysWithValues: summary.ways.map { ($0.places, $0.count) })
        let expectedWays = test.ways.map { way in
            (Set([place(way[0].name!, way[1].name), place(way[2].name!, way[3].name)]), way[4].number)
        }
        try expect(ways == Dictionary(uniqueKeysWithValues: expectedWays), "\(test.name): ways \(summary.ways)")
        try expect(summary.detailsStart == test.detailsStart.map { today + $0 }, "\(test.name): where details start")
    }

    for test in fixture.columnCases {
        let columns = ActivitySummary.columns(
            from: today + test.first, to: today + test.last, firstWeekday: test.firstWeekday
        )
        try expect(columns.count == test.count, "\(test.name): \(columns.count) columns")
        try expect(columns.first == today + test.start[0]...today + test.start[1], "\(test.name): the first column")
        try expect(columns.last == today + test.end[0]...today + test.end[1], "\(test.name): the last column")
    }
}

func testActivityJournalReadsTheSharedLines() throws {
    for line in try fixture("activity-cases.json", as: ActivityFixture.self).lines {
        var text = line.text
        let event = text.withUTF8 { ActivityEvent(line: $0[...]) }
        let keys = [event?.place.app, event?.place.collection, event?.origin?.app, event?.origin?.collection]
        let numbers = event.map { [UInt64($0.hour)] + keys.map { $0?.number } }
        try expect(numbers == line.event, "\(line.text): \(String(describing: numbers))")
        if let event, line.text.split(separator: "\t").count == 5 {
            try expect(event.line == line.text, "a line should stay the same: \(event.line)")
        }
    }
}

/// Some apps need seconds to start, and nobody waits for them.
func testASlowStartCountsWhereItWasChosen() throws {
    let app = testApp
    let settings = app.settings
    let controller = SwitcherUsageController(app: app)
    defer {
        controller.clearStatistics()
        app.settings = settings
    }
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: [:])
    let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: [:])
    controller.clearStatistics()
    app.settings.switcherUsageTrackingEnabled = true
    app.settings.configurations = [work, study]
    app.settings.selectedConfigurationID = work.id
    let choice = controller.currentChoice
    app.settings.selectedConfigurationID = study.id
    controller.recordUsage(for: "/Applications/Fast.app", displayName: "Fast")
    controller.recordUsage(for: "/Applications/Slow.app", displayName: "Slow", choice: choice)
    controller.flush()
    let events = try loadedHistory(controller.loadHistory).events
    try expect(
        events.map(\.place.collection) == [study, work].map { ActivityKey(identifier: $0.id.uuidString) },
        "the slow app belongs to the collection in which somebody has chosen it: \(events)"
    )
}

private func loadedHistory(
    _ load: (@escaping (_ history: ActivityHistory, _ names: [ActivityKey: String]) -> Void) -> Void
) throws -> ActivityHistory {
    var loaded: ActivityHistory?
    load { history, _ in loaded = history }
    let limit = Date().addingTimeInterval(5)
    while loaded == nil, Date() < limit {
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    }
    return try require(loaded, "expected the history")
}

func testActivityJournalKeepsAYearAndForgetsApps() throws {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsActivityTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let ledger = UsageStatisticsLedger(store: UsageStatisticsStore(url: folder.appendingPathComponent("usage.json")))
    let study = UUID()
    let now = Date()
    func open(_ app: String, after origin: String?, at date: Date, _ time: TimeInterval) {
        ledger.recordUsage(
            for: "/Applications/\(app).app",
            displayName: app,
            collection: study,
            origin: origin.map { UsageStatisticsLedger.Place(app: "/Applications/\($0).app", collection: study) },
            monotonicTime: time,
            date: date
        )
    }
    open("Editor", after: nil, at: now.addingTimeInterval(-400 * 86_400), 0)
    open("Editor", after: "Browser", at: now.addingTimeInterval(-3 * 86_400), 10)
    open("Browser", after: "Editor", at: now, 20)
    ledger.flush()

    let url = folder.appendingPathComponent("activity.tsv")
    let journal = ActivityJournal(url: url)
    try expect(journal.events().count == 2, "events should go after a year: \(journal.events())")
    let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
    try expect(!text.contains("Editor") && !text.contains(study.uuidString), "the journal should contain no names: \(text)")
    let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    try expect(mode == 0o600, "only the user should be able to read the journal")

    // An incomplete line must not take the next one along, and must not get lost with the first change. The one before
    // it comes from a clock that was wrong.
    let file = try FileHandle(forUpdating: url)
    try file.seekToEnd()
    try file.write(contentsOf: Data("12\t00000000000b\t-\t-\t-\n49957".utf8))
    try file.close()
    open("Editor", after: "Browser", at: now, 40)
    ledger.flush()
    try expect(journal.events().count == 3, "a damaged line should cost only itself: \(journal.events())")
    ledger.removeStatistics(for: ["/Applications/Browser.app"])
    let editor = ActivityKey(identifier: "/Applications/Editor.app")
    try expect(journal.events().map(\.place.app) == [editor, editor], "a forgotten app should be gone")
    try expect(journal.events().allSatisfy { $0.origin == nil }, "a forgotten app should be gone as the one before too")
    let copy = SecureLocalStorage.damagedCopyURL(of: url)
    try expect(FileManager.default.fileExists(atPath: copy.path), "damaged lines should be kept in a copy")

    // Nobody should find out from the other numbers that there was one more app.
    let history = try loadedHistory(ledger.loadHistory)
    let summary = ActivitySummary(of: history, filter: ActivityFilter(span: .month), today: ActivityEvent.hour(of: now) / 24)
    try expect(
        summary.total == 2 && summary.columns.last?.counts == [ActivityKey(identifier: study.uuidString): 1] && summary.detailsStart == nil,
        "the page should only know about Editor, but it has \(summary.total) in \(summary.columns.map(\.counts))"
    )

    ledger.clear()
    try expect(
        !FileManager.default.fileExists(atPath: url.path) && !FileManager.default.fileExists(atPath: copy.path),
        "clearing should delete the journal"
    )
}

func testActivityRingKeepsCollectionsTogether() throws {
    let study = activityKey("study")
    let work = activityKey("work")
    func place(_ app: String, _ collection: ActivityKey?) -> ActivityEvent.Place {
        ActivityEvent.Place(app: activityKey(app), collection: collection)
    }
    func way(_ first: ActivityEvent.Place, _ second: ActivityEvent.Place, _ count: Int) -> ActivitySummary.Way {
        ActivitySummary.Way(places: [first, second], count: count)
    }
    let editor = place("editor", study)
    let browser = place("browser", study)
    let mail = place("mail", work)
    let old = place("notes", activityKey("a removed collection"))
    let ring = ActivityRing(
        ways: [way(editor, browser, 5), way(browser, mail, 2), way(mail, old, 1)],
        collections: [study, work]
    )
    try expect(ring.nodes.map(\.place) == [browser, editor, mail, old], "study, work, others: \(ring.nodes)")
    try expect(ring.arcs.map(\.collection) == [study, work, nil], "an arc for each collection, and one for the others")
    try expect(ring.nodes.map(\.angle) == ring.nodes.map(\.angle).sorted(), "the order should be clockwise")
    for (node, arc) in zip(ring.nodes, [0, 0, 1, 2]) {
        try expect(ring.arcs[arc].start < node.angle && node.angle < ring.arcs[arc].end, "an app belongs below its arc")
    }
    try expect(ring.arcs.last!.end < 2 * .pi, "the circle should not close")
    try expect(ring.neighbors(of: 0).map(\.node) == [1, 2], "the most used way should come first")

    let many = (0..<30).map { way(place("app \($0)", study), editor, 30 - $0) }
    let limited = ActivityRing(ways: many, collections: [study])
    try expect(limited.nodes.count == ActivityRing.maximumApps, "rare apps should be left out")
    try expect(limited.lines.count == ActivityRing.maximumApps - 1, "ways to them as well")
    try expect(ActivityRing(ways: [], collections: [study]).nodes.isEmpty, "nothing without ways")
}

func testActivityPageStartsWithWhatItKnows() throws {
    let controller = UsageStatisticsController(app: testApp)
    let saved = testApp.settings
    defer { testApp.settings = saved }
    let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: [:], colorNumber: 1)
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: [:], colorNumber: 0)
    testApp.settings.configurations = [study, work]
    let now = Date(timeIntervalSince1970: 1_798_000_000)
    let hour = ActivityEvent.hour(of: now)
    let editor = activityKey("editor")

    // After the update from an older version there are only plain counts.
    var history = ActivityHistory(countsByApp: [editor: 9], countsByDay: [hour / 24 - 1: 4], total: 9)
    controller.show(history, names: [editor: "Editor"], now: now)
    try expect(controller.filter.span == .all && controller.summary.total == 9, "old counts should be visible at once")
    try expect(controller.limit != nil, "the page should say that details are missing")
    try expect(controller.collections.isEmpty, "a collection without anything to show needs no filter")

    let key = ActivityKey(identifier: study.id.uuidString)
    history.events = [
        ActivityEvent(hour: hour, place: .init(app: editor, collection: key), origin: nil),
        ActivityEvent(hour: hour, place: .init(app: editor, collection: nil), origin: nil)
    ]
    controller.show(history, names: [editor: "Editor"], now: now)
    try expect(controller.collections.map(\.name) == ["Study"], "only collections with something to show")
    let counts = controller.summary.apps[0].counts
    try expect(controller.describe(counts) == "9 times: Study 1, others 8", controller.describe(counts))
    try expect(controller.describe([key: 1]) == "once in Study", controller.describe([key: 1]))
    try expect(controller.describe([nil: 8]) == "8 times", controller.describe([nil: 8]))

    // The journal still knows a collection that is gone.
    controller.filter.collection = key
    testApp.settings.configurations = [work]
    controller.show(history, names: [editor: "Editor"], now: now)
    try expect(controller.filter.collection == nil, "a filter that nobody can see must not stay")
}

func testActivityWordsSayWhatIsShown() throws {
    var words = ActivityWords(locale: Locale(identifier: "en_GB"))
    words.calendar.firstWeekday = 2
    let today = 20_815
    func sentence(_ change: (inout ActivityFilter) -> Void) -> String {
        var filter = ActivityFilter()
        change(&filter)
        return words.sentence(
            count: 1_412, app: filter.app == nil ? nil : "Firefox", collection: filter.collection == nil ? nil : "Study", filter: filter
        ).map(\.text).joined()
    }
    let key = activityKey("anything")
    let expected = [
        (sentence { _ in }, "You opened apps 1,412 times in the last 7 days."),
        (sentence { $0.span = .all }, "You opened apps 1,412 times so far."),
        (
            sentence { ($0.span, $0.app, $0.collection, $0.weekday, $0.hour) = (.month, key, key, 1, 10) },
            "You opened Firefox 1,412 times in Study in the last 30 days, on Tuesdays from 10 to 11."
        ),
        (sentence { $0.days = today...today }, "You opened apps 1,412 times on Monday 28 December."),
        (sentence { $0.days = today - 7...today - 1 }, "You opened apps 1,412 times from 21 Dec to 27 Dec."),
        (sentence { $0.days = today - 27...today }, "You opened apps 1,412 times in December 2026."),
        (words.shortName(of: today...today, amongDays: 7), "Mon"),
        (words.shortName(of: today...today, amongDays: 30), "28 Dec"),
        (words.shortName(of: today - 27...today, amongDays: 300), "Dec"),
        (words.times(1), "once"),
        (words.weekday(6), "Sunday"),
        (words.hours(9), "9 to 10"),
        (words.hours(23), "23 to 24"),
        (words.perDay(149, days: 100), "About once a day"),
        (words.perDay(10, days: 100), "Less than once a day"),
        (words.perDay(490, days: 10), "About 49 times a day"),
        (ActivityWords(locale: Locale(identifier: "en_US")).hours(11), "11 AM to 12 PM"),
        (ActivityWords(locale: Locale(identifier: "en_US")).hours(23), "11 PM to 12 AM")
    ]
    for (text, wanted) in expected {
        // macOS puts a narrow space before AM and PM.
        let text = text.replacingOccurrences(of: "\u{202f}", with: " ")
        try expect(text == wanted, "\(text) instead of \(wanted)")
    }
    try expect(words.firstWeekday == 0, "Monday should be the first day")
}
