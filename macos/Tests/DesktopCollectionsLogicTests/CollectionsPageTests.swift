import AppKit

private let app = testApp
private let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1, "right": 4])
private let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2, "right": 5])
private let home = DesktopConfiguration(id: UUID(), name: "Home", assignments: ["left": 3, "right": 6])

private func addCollections() {
    app.displays = [display("left"), display("right", name: "Monitor")]
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work, study, home])
}

private func makePage() -> CollectionsPageModel {
    addCollections()
    let page = CollectionsPageModel(app: app)
    page.refresh()
    return page
}

func testLookingAtACollectionDoesNotSwitchToIt() throws {
    let bubbles = makePage()
    let page = DesktopsPageModel(app: app)
    page.refresh()
    page.show(study.id)
    bubbles.select(.collection(study.id))
    try expect(page.state.displays.map(\.desktop) == [2, 5], "the page should show the desktops of the chosen collection")
    try expect(app.settings.selectedConfigurationID == work.id, "looking at a collection must not change the current one")

    page.setDesktop(7, displayID: "left")
    page.setDesktopName("Writing", desktop: 5)
    page.setDisplayName("Desk", displayID: "right")
    bubbles.rename(study.id, to: "  Thesis ")
    bubbles.rename(work.id, to: "   ")
    let collections = app.settings.configurations
    try expect(collections.map(\.name) == ["Work", "Thesis", "Home"], "names should be trimmed, and an empty one refused")
    try expect(collections[1].assignments == ["left": 7, "right": 5], "only the chosen display should change")
    try expect(collections[0].assignments == work.assignments, "the current collection must stay as it is")
    try expect(app.settings.selectedConfigurationID == work.id, "changes must not switch desktops either")

    let shown = page.state.displays
    try expect(shown.map(\.desktopName) == ["", "Writing"], "the name belongs to the desktop")
    try expect(shown.map(\.name) == ["Display", "Desk"], "a name replaces the one from macOS")
    try expect(page.collections(using: 1, displayID: "left") == ["Work"], "the page should say who shares a desktop")
}

func testCollectionsChangeTheirOrder() throws {
    let page = makePage()
    let names = { app.settings.configurations.map(\.name) }
    try expect(!page.canMove(work.id, by: -1) && page.canMove(work.id, by: 1), "the first one can only go down")

    page.move(work.id, by: 1)
    try expect(names() == ["Study", "Work", "Home"], "expected one step down, got \(names())")
    page.move(work.id, by: -1)
    try expect(names() == ["Work", "Study", "Home"], "expected one step up, got \(names())")
    page.move(work.id, onto: home.id)
    try expect(names() == ["Study", "Home", "Work"], "a bubble dropped on the last one should become the last")
    page.move(work.id, onto: study.id)
    try expect(names() == ["Work", "Study", "Home"], "a bubble dropped on the first one should become the first")
    try expect(page.selectedID == .collection(work.id), "the page should keep showing the same collection")
}

func testAppsWithoutACollection() throws {
    let page = makePage()
    defer {
        runningTestApps = []
        app.settings.switcherCollectionApps = nil
        app.appSettingsController.reload()
    }
    // Like Safari: /Applications has only a link, and the running app reports where it leads.
    let folder = AppPaths.support.appendingPathComponent("Linked", isDirectory: true)
    let original = folder.appendingPathComponent("System/Browser.app", isDirectory: true)
    let link = folder.appendingPathComponent("Browser.app")
    try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
    runningTestApps = [
        TestApplication(path: original.path, processIdentifier: 900_001),
        TestApplication(path: folder.appendingPathComponent("Notes.app").path, processIdentifier: 900_002)
    ]
    app.settings.switcherCollectionApps = [study.id.uuidString: [known(link.path, "Browser")]]
    app.appSettingsController.reload()

    page.refresh()
    let unsorted = page.content.apps(in: .unsorted)
    try expect(unsorted.map(\.app.name) == ["Notes"], "an app in a collection is no app without one")
    let sorted = page.content.apps(in: .collection(study.id))
    try expect(sorted.map(\.app.isRunning) == [true], "a link and its app are the same")

    page.openAppID = unsorted.first?.id
    page.drop(try require(unsorted.first, "expected an app").app, on: [.collection(home.id)], keeps: false)
    page.refresh()
    try expect(page.content[.unsorted] == nil, "nothing is left to sort")
    page.toggle(page.content.apps(in: .collection(home.id))[0].app, in: .collection(home.id))
    page.refresh()
    try expect(page.content[.unsorted] != nil && page.openApp?.name == "Notes", "the options should not close by themselves")
}

func testUnfinishedEditsSurviveNewerSettings() throws {
    var draft = TextDraft("Work")
    draft.update(saved: "Study")
    try expect(draft.text == "Study" && draft.edited == nil, "a field that nobody edits shows the newest value")
    draft.text = "Thesis"
    draft.update(saved: "Home")
    try expect(draft.edited == "Thesis", "a newer value must not replace what somebody types")
    draft.text = "Home"
    try expect(draft.edited == nil, "there is nothing to save if the text is the same again")
}

func testDisplayArrangementLooksLikeTheDesk() throws {
    let area = CGSize(width: 700, height: 190)
    let laptop = CGRect(x: 0, y: 0, width: 1512, height: 945)
    let nextToIt = DisplayArrangement.screens([laptop, CGRect(x: 1512, y: 120, width: 2560, height: 1440)], in: area)
    try expect(nextToIt[0].maxX < nextToIt[1].minX, "displays next to each other must not touch")
    try expect(nextToIt[0].minY > nextToIt[1].minY, "the monitor stands higher than the laptop")
    try expect(nextToIt[0].width < nextToIt[1].width, "the monitor is larger than the laptop")

    let below = DisplayArrangement.screens([laptop, CGRect(x: -500, y: 945, width: 2560, height: 1440)], in: area)
    try expect(
        below[0].minY >= below[1].maxY + DisplayArrangement.footHeight - 0.01,
        "the name of the upper display needs space above the lower one"
    )
    for screens in [nextToIt, below] {
        let size = DisplayArrangement.size(of: screens)
        try expect(size.width <= area.width && size.height <= area.height + 0.01, "the drawing \(size) must fit into \(area)")
    }
    try expect(DisplayArrangement.screens([.zero], in: area).isEmpty, "a display without a size cannot be drawn")
}
