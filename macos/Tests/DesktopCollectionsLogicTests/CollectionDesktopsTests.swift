import AppKit

private let app = testApp
private let displays = [display("laptop"), display("monitor")]

/// Counts desktops like macOS: across all displays, one after the other.
private final class FakeDesktops: DesktopSpaces {
    struct Refusal: LocalizedError {
        var errorDescription: String? { "The Dock does not answer." }
    }

    // The changer works in the background while a test looks at them.
    @Locked private(set) var spaces: [String: [SpaceID]]
    @Locked private(set) var changes: [String] = []
    private var newest: SpaceID = 1000
    var refuses = false
    /// How often somebody still sees a desktop that they are leaving.
    var visible: [SpaceID: Int] = [:]

    init(_ spaces: [String: [SpaceID]]) {
        self.spaces = spaces
    }

    var numbers: DesktopNumbers {
        var number = 0
        return displays.reduce(into: [:]) { numbers, display in
            for spaceID in spaces[display.id] ?? [] {
                number += 1
                numbers[display.id, default: [:]][number] = spaceID
            }
        }
    }

    func desktops(on displayID: String) throws -> [SpaceID] {
        spaces[displayID] ?? []
    }

    func exists(_ spaceID: SpaceID) -> Bool {
        spaces.values.contains { $0.contains(spaceID) }
    }

    func isVisible(_ spaceID: SpaceID) -> Bool {
        visible[spaceID, default: 0] -= 1
        return visible[spaceID, default: 0] >= 0
    }

    func addDesktop(on displayID: String) throws {
        guard !refuses else { throw Refusal() }
        newest += 1
        spaces[displayID, default: []].append(newest)
        changes.append("add \(displayID)")
    }

    func removeDesktop(_ spaceID: SpaceID) throws {
        guard !refuses else { throw Refusal() }
        spaces = spaces.mapValues { $0.filter { $0 != spaceID } }
        changes.append("remove \(spaceID)")
    }

    func closeMissionControl() throws {
        changes.append("close")
    }
}

@propertyWrapper
private final class Locked<Value> {
    private let lock = NSLock()
    private var value: Value

    init(wrappedValue: Value) {
        value = wrappedValue
    }

    var wrappedValue: Value {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

/// Runs a test with invented desktops and a page that notes its questions instead of asking them.
private func withDesktops(
    _ spaces: [String: [SpaceID]],
    collections: [(name: String, desktops: [Int])],
    _ test: (FakeDesktops, CollectionsPageModel, _ answers: Answers) throws -> Void
) throws {
    let desktops = FakeDesktops(spaces)
    let answers = Answers()
    let previousReader = app.spaceService.readDesktopSpaceMap
    let previousChanger = app.collectionDesktopsController.changer
    app.displays = displays
    app.desktopSpaceIDByDisplayID = desktops.numbers
    app.spaceService.readDesktopSpaceMap = {
        NativeDesktopSpaceMap(desktopSpaceIDByDisplayID: desktops.numbers, managedDisplayIDByDisplayID: [:])
    }
    app.collectionDesktopsController.changer = DesktopChanger(spaces: desktops, animationTime: 0, patience: 0.1)
    app.settings = AppSettings(selectedConfigurationID: nil, configurations: collections.map { collection in
        DesktopConfiguration(
            id: UUID(),
            name: collection.name,
            assignments: ["laptop": collection.desktops[0], "monitor": collection.desktops[1]]
        )
    })
    defer {
        app.spaceService.readDesktopSpaceMap = previousReader
        app.collectionDesktopsController.changer = previousChanger
        app.desktopSpaceIDByDisplayID = [:]
        app.managedDisplayIDByDisplayID = [:]
        app.settings.switcherCollectionApps = nil
        app.appSettingsController.reload()
    }
    let page = CollectionsPageModel(app: app)
    page.ask = answers.answer
    page.refresh()
    try test(desktops, page, answers)
}

private final class Answers {
    var questions: [Question] = []
    /// Nothing stands for Cancel.
    var next: Int? = 0

    func answer(_ question: Question, _ answer: (Int) -> Void) {
        questions.append(question)
        next.map(answer)
    }
}

private func waitForDesktops() throws {
    let deadline = Date().addingTimeInterval(5)
    while app.collectionDesktopsController.isChanging, Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
    try expect(!app.collectionDesktopsController.isChanging, "the desktops should be done")
}

private func collections() -> [String: [Int?]] {
    Dictionary(uniqueKeysWithValues: app.settings.configurations.map {
        ($0.name, [$0.assignments["laptop"], $0.assignments["monitor"]])
    })
}

private func id(_ name: String) throws -> UUID {
    try require(app.settings.configurations.first { $0.name == name }?.id, "\(name) should exist")
}

func testEveryDesktopStartsAsACollection() throws {
    func numbers(_ desktops: DesktopNumbers) -> [[Int?]] {
        SettingsStore.defaultConfigurations(displays: displays, desktops: desktops)
            .map { [$0.assignments["laptop"], $0.assignments["monitor"]] }
    }
    try expect(numbers(["laptop": [1: 10, 2: 11, 3: 12], "monitor": [4: 20]]) == [[1, 4], [2, 4], [3, 4]], "no desktop should be missing")
    try expect(numbers(["laptop": [1: 10], "monitor": [2: 20]]) == [[1, 2]], "one desktop is one collection")
    try expect(numbers(["laptop": [1: 10, 2: 11]]) == [[1, 1], [2, 2]], "displays without own Spaces show the same desktop")

    let settings = SettingsReset.factorySettings(displays: displays, desktops: ["laptop": [1: 10, 2: 11], "monitor": [3: 20, 4: 21]])
    try expect(settings.configurations.map(\.assignments) == [["laptop": 1, "monitor": 3], ["laptop": 2, "monitor": 4]], "a reset starts the same way")
}

func testCollectionsFollowTheirDesktops() throws {
    func follow(_ start: [[Int]], from old: DesktopNumbers, to new: DesktopNumbers, names: [String: String]? = nil) -> ([[Int?]], [String: String]?) {
        var settings = AppSettings(selectedConfigurationID: nil, configurations: start.enumerated().map { index, numbers in
            DesktopConfiguration(id: UUID(), name: "\(index)", assignments: Dictionary(uniqueKeysWithValues: zip(["laptop", "monitor"], numbers)))
        })
        settings.desktopNames = names
        let didChange = CollectionDesktops.follow(&settings, displays: displays, from: old, to: new)
        let numbers = settings.configurations.map { [$0.assignments["laptop"], $0.assignments["monitor"]] }
        return (didChange == (numbers != start || settings.desktopNames != names) ? numbers : [], settings.desktopNames)
    }
    let old: DesktopNumbers = ["laptop": [1: 10, 2: 11], "monitor": [3: 20, 4: 21]]
    let names = ["1": "Mail", "4": "Board"]

    let added = follow([[1, 4], [2, 3]], from: old, to: ["laptop": [1: 10, 2: 11, 3: 12], "monitor": [4: 20, 5: 21]], names: names)
    try expect(added.0 == [[1, 5], [2, 4]], "a new desktop on the laptop moves the numbers of the monitor, got \(added.0)")
    try expect(added.1 == ["1": "Mail", "5": "Board"], "names belong to desktops, got \(added.1 ?? [:])")

    let sorted = follow([[1, 3], [2, 4]], from: old, to: ["laptop": [1: 11, 2: 10], "monitor": [3: 20, 4: 21]], names: names)
    try expect(sorted.0 == [[2, 3], [1, 4]], "a collection keeps its desktop in another order, got \(sorted.0)")
    try expect(sorted.1 == ["2": "Mail", "4": "Board"], "names move along")

    let removed = follow([[1, 3], [2, 4]], from: old, to: ["laptop": [1: 11], "monitor": [2: 20, 3: 21]])
    try expect(removed.0 == [[1, 2], [1, 3]], "without its desktop, a collection shares the one that took its number, got \(removed.0)")

    let unplugged = follow([[3, 1], [4, 2]], from: ["laptop": [3: 10, 4: 11], "monitor": [1: 20, 2: 21]], to: ["laptop": [1: 10, 2: 11]])
    try expect(unplugged.0 == [[1, 1], [2, 2]], "the numbers of a display that is gone should wait for it, got \(unplugged.0)")

    let early = follow([[1, 4], [2, 5]], from: ["laptop": [1: 10, 2: 11], "monitor": [3: 20, 4: 21]], to: ["laptop": [1: 10, 2: 11, 3: 12], "monitor": [4: 20, 5: 21]])
    try expect(early.0 == [[1, 4], [2, 5]], "macOS had not counted all desktops yet, so the numbers were right, got \(early.0)")

    let same = follow([[1, 3], [2, 4]], from: old, to: old, names: names)
    try expect(same.0 == [[1, 3], [2, 4]] && same.1 == names, "nothing changes on its own")
}

func testNumbersOfAnotherArrangementMoveTogether() throws {
    func fit(_ laptop: [Int?], _ monitor: [Int?], in desktops: DesktopNumbers) -> [[Int?]] {
        var settings = AppSettings(selectedConfigurationID: nil, configurations: zip(laptop, monitor).map {
            DesktopConfiguration(id: UUID(), name: "", assignments: ["laptop": $0, "monitor": $1].compactMapValues { $0 })
        })
        CollectionDesktops.fit(&settings, displays: displays, desktops: desktops)
        return [settings.configurations.map { $0.assignments["laptop"] }, settings.configurations.map { $0.assignments["monitor"] }]
    }
    // The monitor comes first now, and the collections were in no special order.
    let desktops: DesktopNumbers = ["monitor": [1: 20, 2: 21], "laptop": [3: 10, 4: 11]]
    try expect(fit([1, 2], [4, 3], in: desktops) == [[3, 4], [2, 1]], "all numbers of a display should move together")
    try expect(fit([3, 4], [nil, nil], in: desktops) == [[3, 4], [1, 2]], "a new display should get its desktops in order")
    try expect(fit([3, 9], [1, 2], in: desktops) == [[3, 9], [1, 2]], "a desktop that somebody removed stays missing")
    try expect(fit([42, nil], [nil, nil], in: [:]) == [[42, 2], [5, 6]], "without knowing the desktops, each display counts as four")
}

func testANewCollectionAsksForItsDesktop() throws {
    // The laptop has a free desktop, the monitor has none.
    let desktops: [String: [SpaceID]] = ["laptop": [10, 11, 12], "monitor": [20, 21]]
    let start = [(name: "Work", desktops: [1, 5]), (name: "Study", desktops: [2, 4])]

    try withDesktops(desktops, collections: start) { desktops, page, answers in
        page.add()
        try expect(answers.questions == [.addDesktop(displayCount: 2)], "the first desktop needs an answer")
        try expect(app.settings.automaticallyManageSpacesForCollections == true, "the answer should be remembered")
        try expect(collections()["Collection 3"] == [3, 5], "until then it uses the free desktop and shares the other, got \(collections())")
        try waitForDesktops()
        try expect(desktops.changes.first == "add monitor", "only the monitor needs a desktop, got \(desktops.changes)")
        try expect(collections() == ["Work": [1, 5], "Study": [2, 4], "Collection 3": [3, 6]], "got \(collections())")
        try expect(page.renamedID == page.selectedID?.collectionID, "the new collection should wait for its name")

        page.add()
        page.add()
        try waitForDesktops()
        try expect(answers.questions.count == 1, "nobody should be asked twice")
        try expect(
            collections() == ["Work": [1, 7], "Study": [2, 6], "Collection 3": [3, 8], "Collection 4": [4, 9], "Collection 5": [5, 10]],
            "every collection should have its own desktops, got \(collections())"
        )
    }

    try withDesktops(desktops, collections: start) { desktops, page, answers in
        answers.next = 1
        page.add()
        page.add()
        try waitForDesktops()
        try expect(answers.questions.count == 1 && app.settings.automaticallyManageSpacesForCollections == false, "a no should be remembered as well")
        try expect(!desktops.changes.contains { $0 != "close" }, "no desktop may change without permission, got \(desktops.changes)")
        try expect(collections()["Collection 4"] == [3, 5], "it shares the desktops of the collection that was open, got \(collections())")
    }

    try withDesktops(["laptop": [10, 11], "monitor": [20, 21]], collections: [(name: "Work", desktops: [1, 3])]) { _, page, answers in
        page.add()
        try expect(answers.questions.isEmpty, "free desktops need no question")
        try expect(app.settings.automaticallyManageSpacesForCollections == nil, "nobody was asked")
        try expect(collections()["Collection 2"] == [2, 4], "got \(collections())")
    }
}

func testARemovedCollectionTakesOnlyItsOwnDesktops() throws {
    let desktops: [String: [SpaceID]] = ["laptop": [10, 11, 12], "monitor": [20, 21, 22]]
    let start = [(name: "Work", desktops: [1, 4]), (name: "Study", desktops: [2, 5]), (name: "Home", desktops: [3, 6])]

    try withDesktops(desktops, collections: start) { desktops, page, answers in
        answers.next = nil
        page.remove(try id("Study"))
        try expect(answers.questions == [.removeDesktops(of: "Study", appCount: 0, count: 2)], "the first desktop that goes needs an answer")
        try expect(collections().count == 3 && app.settings.automaticallyManageSpacesForCollections == nil, "Cancel changes nothing")

        answers.next = 0
        page.remove(try id("Study"))
        try waitForDesktops()
        try expect(desktops.spaces == ["laptop": [10, 12], "monitor": [20, 22]], "its own desktops should go, got \(desktops.spaces)")
        try expect(collections() == ["Work": [1, 3], "Home": [2, 4]], "the others keep theirs, got \(collections())")
        try expect(app.settings.automaticallyManageSpacesForCollections == true, "the answer should be remembered")

        app.settings.switcherCollectionApps = [try id("Home").uuidString: [known("com.example.notes", "Notes")]]
        app.appSettingsController.reload()
        page.refresh()
        answers.next = nil
        page.remove(try id("Home"))
        try expect(answers.questions.last == .remove("Home", appCount: 1, desktopCount: 2), "the usual question should mention the app and the desktops")
        try expect(collections().count == 2, "Cancel changes nothing")
    }

    try withDesktops(desktops, collections: start) { desktops, page, answers in
        answers.next = 1
        page.remove(try id("Study"))
        page.remove(try id("Home"))
        try waitForDesktops()
        try expect(answers.questions.count == 1, "nobody should be asked twice, and an empty collection is no loss")
        try expect(!desktops.changes.contains { $0 != "close" } && collections() == ["Work": [1, 4]], "the desktops should stay, got \(desktops.changes)")
    }

    try withDesktops(desktops, collections: start) { desktops, page, answers in
        app.settings.automaticallyManageSpacesForCollections = true
        answers.next = nil
        page.remove(try id("Study"))
        try expect(answers.questions == [.remove("Study", appCount: 0, desktopCount: 2)], "desktops never go without a question")
        try expect(collections().count == 3 && desktops.changes.isEmpty, "Cancel changes nothing, got \(desktops.changes)")
    }

    let shared = [start[0], (name: "Study", desktops: [2, 5]), (name: "Home", desktops: [2, 6])]
    try withDesktops(desktops, collections: shared) { desktops, page, _ in
        page.remove(try id("Study"))
        try waitForDesktops()
        try expect(desktops.spaces == ["laptop": [10, 11, 12], "monitor": [20, 22]], "a shared desktop should stay, got \(desktops.spaces)")
        try expect(collections() == ["Work": [1, 4], "Home": [2, 5]], "got \(collections())")
    }
}

func testMatchingDesktopsToCollections() throws {
    let shared = [(name: "Work", desktops: [2, 6]), (name: "Study", desktops: [2, 6]), (name: "Home", desktops: [4, 6])]
    try withDesktops(["laptop": [10, 11, 12, 13], "monitor": [20, 21]], collections: shared) { desktops, _, answers in
        let page = DesktopsPageModel(app: app)
        page.ask = answers.answer
        page.refresh()
        let match = try require(page.state.match, "the page should offer to repair this")
        try expect(match.sharedDesktops > 0 && match.leftOverDesktops == 1, "got \(match)")
        answers.next = nil
        page.matchDesktops()
        try waitForDesktops()
        try expect(answers.questions == [.removeLeftOverDesktops(1)], "a desktop that would go needs an answer, got \(answers.questions)")
        try expect(!desktops.changes.contains { $0 != "close" }, "Cancel changes nothing")

        answers.next = 0
        page.matchDesktops()
        try waitForDesktops()
        try expect(desktops.spaces["laptop"] == [10, 11, 13], "only the desktop that nobody uses should go, got \(desktops.spaces)")
        try expect(
            collections() == ["Work": [2, 5], "Study": [1, 4], "Home": [3, 6]],
            "collections keep their desktop if they can, got \(collections())"
        )
        page.matchDesktops()
        try waitForDesktops()
        try expect(answers.questions.count == 2 && desktops.spaces["monitor"]?.count == 3, "nothing is left to do")
        page.refresh()
        try expect(page.state.match == nil, "the offer should go, got \(String(describing: page.state.match))")
    }
}

func testDesktopsChangeOneAfterTheOther() throws {
    let desktops = FakeDesktops(["laptop": [10, 11, 12]])
    let changer = DesktopChanger(spaces: desktops, animationTime: 0, patience: 0.1)
    var results: [DesktopChanger.Result] = []
    func change(_ change: DesktopChanger.Change) throws -> DesktopChanger.Result {
        let count = results.count
        changer.perform(change) { results.append($0) }
        let deadline = Date().addingTimeInterval(5)
        while results.count == count, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        return try require(results.last, "the change should end")
    }

    desktops.visible = [11: 3]
    try expect(try change(.init(removals: [11])).problems.isEmpty, "a desktop that the user leaves can go")
    try expect(desktops.changes == ["remove 11", "close"], "Mission Control should close again, got \(desktops.changes)")

    desktops.visible = [12: 1000]
    try expect(try change(.init(removals: [12])).problems.count == 1, "a visible desktop has to stay")
    try expect(desktops.spaces == ["laptop": [10, 12]], "got \(desktops.spaces)")

    let result = try change(.init(additions: ["laptop": 2]))
    try expect(result.added["laptop"].map { Array(desktops.spaces["laptop"]!.suffix(2)) == $0 } == true, "got \(result)")

    desktops.refuses = true
    let refused = try change(.init(additions: ["laptop": 1], removals: [10]))
    try expect(refused.problems == ["The Dock does not answer.", "The Dock does not answer."], "got \(refused.problems)")
    try expect(refused.added.isEmpty && desktops.changes.last == "close", "Mission Control may not stay open")
}
