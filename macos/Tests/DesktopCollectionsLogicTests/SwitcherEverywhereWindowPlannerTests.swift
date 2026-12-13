import Foundation

func testSwitcherEverywhereMultiWindowAppsFollowWindows() throws {
    let model = makeModel(mode: .separateTopRow)
    let firstCollectionID = model.rows[1].configuration.id
    let secondCollectionID = model.rows[2].configuration.id
    let plan = SwitcherEverywhereWindowPlanner.plan(
        rows: model.rows,
        everywhereItems: model.everywhereItems,
        windowPerCollectionItemKeys: ["id:shared"],
        openWindowItemKeys: ["id:shared"],
        windowSpaceIDsByItemKey: ["id:shared": [10]],
        targetSpaceIDsByConfigurationID: [
            firstCollectionID: [10],
            secondCollectionID: [20]
        ],
        sortItems: { $0.name < $1.name }
    )

    try expect(plan.rows[0].items.map(\.name) == ["Shared"], "the Everywhere row should keep the launcher")
    try expect(
        itemNames(plan.rows[1]) == ["Alpha", "Shared", "Unknown"],
        "a shared multi-window app should join a collection containing one of its windows"
    )
    try expect(
        plan.rows[1].items.first(where: { $0.name == "Shared" })?.collectionRole == .everywhereWindow,
        "the inserted app should retain its Everywhere-window role"
    )
    try expect(
        !plan.rows[2].items.contains(where: { $0.name == "Shared" }),
        "the app should stay out of collections where it has no window"
    )
    try expect(
        plan.everywhereItems[0].showsEverywhereOpenWindowAccent,
        "a quick-access app with an open window should use the blue accent"
    )
}

func testSwitcherEverywhereSharedWindowsUseOpenAccent() throws {
    let model = makeModel(mode: .separateTopRow)
    let plan = SwitcherEverywhereWindowPlanner.plan(
        rows: model.rows,
        everywhereItems: model.everywhereItems,
        windowPerCollectionItemKeys: [],
        openWindowItemKeys: ["id:shared"],
        windowSpaceIDsByItemKey: ["id:shared": [10]],
        targetSpaceIDsByConfigurationID: [:],
        sortItems: { $0.name < $1.name }
    )

    try expect(
        plan.rows[0].items[0].showsEverywhereOpenWindowAccent,
        "an open shared-window app should be accented in the Everywhere row"
    )
    try expect(
        !plan.rows[1].items.contains(where: { $0.name == "Shared" }),
        "an unflagged shared-window app should not be inserted into collection rows"
    )
}

func testSwitcherMergedMultiWindowAppsFollowWindows() throws {
    let model = makeModel(mode: .mergedIntoCollections)
    let firstCollectionID = model.rows[0].configuration.id
    let secondCollectionID = model.rows[1].configuration.id
    let plan = SwitcherEverywhereWindowPlanner.plan(
        rows: model.rows,
        everywhereItems: model.everywhereItems,
        windowPerCollectionItemKeys: ["id:shared"],
        openWindowItemKeys: ["id:shared"],
        windowSpaceIDsByItemKey: ["id:shared": [10]],
        targetSpaceIDsByConfigurationID: [
            firstCollectionID: [10],
            secondCollectionID: [20]
        ],
        sortItems: { $0.name < $1.name }
    )

    try expect(
        plan.rows[0].items.contains(where: { $0.name == "Shared" }),
        "merged mode should keep the app where it has a window"
    )
    try expect(
        !plan.rows[1].items.contains(where: { $0.name == "Shared" }),
        "window-based membership should override merged mode where no window exists"
    )
}

func testSwitcherExplicitMultiWindowAssignmentsSurviveReconciliation() throws {
    let context = switcherBuilderContext()
    let model = makeModel(
        mode: .separateTopRow,
        collectionApps: [
            context.configurations[0].id.uuidString: [known("shared", "Shared")],
            "__every__": [known("shared", "Shared")]
        ],
        runningItems: [runningItem(id: "shared", name: "Shared")]
    )
    let privateRowID = model.rows[1].configuration.id
    let plan = SwitcherEverywhereWindowPlanner.plan(
        rows: model.rows,
        everywhereItems: model.everywhereItems,
        windowPerCollectionItemKeys: ["id:shared"],
        openWindowItemKeys: [],
        windowSpaceIDsByItemKey: [:],
        targetSpaceIDsByConfigurationID: [privateRowID: [10]],
        sortItems: { $0.name < $1.name }
    )

    try expect(plan.rows[0].items.map(\.name) == ["Shared"], "quick access should keep the launcher")
    try expect(plan.rows[1].items.map(\.name) == ["Shared"], "window reconciliation must preserve explicit collection assignments")
    try expect(
        !plan.everywhereItems[0].showsEverywhereOpenWindowAccent,
        "a running quick-access app without an open window should not use the blue accent"
    )
}
