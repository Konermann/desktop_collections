import Foundation

func testSwitcherSearchOnlyAccentUsesOpenWindowCollection() throws {
    let firstID = UUID()
    let secondID = UUID()
    let configurationIDs = SwitcherSearchOnlyWindowPlanner.configurationIDs(
        containingAny: [20, 99],
        targetSpaceIDsByConfigurationID: [
            firstID: [10],
            secondID: [20]
        ]
    )

    try expect(!configurationIDs.contains(firstID), "a collection without the open window should not use the green accent")
    try expect(configurationIDs.contains(secondID), "the collection containing the open window should use the green accent")
}

func testSwitcherSearchOnlyAccentRequiresAnOpenWindow() throws {
    let configurationID = UUID()
    let configurationIDs = SwitcherSearchOnlyWindowPlanner.configurationIDs(
        containingAny: [],
        targetSpaceIDsByConfigurationID: [configurationID: [10]]
    )

    try expect(configurationIDs.isEmpty, "running without an open collection window should not use the green accent")
}

func testSwitcherSearchOnlyTargetUsesRemoteOpenWindowCollection() throws {
    let currentID = UUID()
    let firstRemoteID = UUID()
    let secondRemoteID = UUID()

    let targetID = SwitcherSearchOnlyWindowPlanner.targetConfigurationID(
        for: [firstRemoteID, secondRemoteID],
        currentConfigurationID: currentID,
        orderedConfigurationIDs: [currentID, secondRemoteID, firstRemoteID]
    )

    try expect(targetID == secondRemoteID, "remote Search Only results should target the first owning collection in collection order")
}

func testSwitcherSearchOnlyTargetStaysLocalWhenWindowIsPresent() throws {
    let currentID = UUID()
    let remoteID = UUID()

    let targetID = SwitcherSearchOnlyWindowPlanner.targetConfigurationID(
        for: [currentID, remoteID],
        currentConfigurationID: currentID,
        orderedConfigurationIDs: [currentID, remoteID]
    )

    try expect(targetID == nil, "a Search Only window in the current collection should stay local and green")
}

func testSwitcherSearchOnlyOpenWindowsJoinOwningCollection() throws {
    let first = DesktopConfiguration(id: UUID(), name: "First", assignments: [:])
    let second = DesktopConfiguration(id: UUID(), name: "Second", assignments: [:])
    var calculator = SwitcherItem(
        id: "calculator",
        name: "Calculator",
        application: nil,
        launchURL: nil,
        iconPath: nil,
        collectionRole: .searchOnly
    )
    calculator.openWindowConfigurationIDs = [second.id]

    let rows = SwitcherSearchOnlyWindowPlanner.addingOpenItems(
        to: [
            SwitcherCollectionRow(configurationIndex: 0, configuration: first, items: []),
            SwitcherCollectionRow(configurationIndex: 1, configuration: second, items: [])
        ],
        searchOnlyItems: [calculator],
        sortItems: { $0.name < $1.name }
    )

    try expect(rows[0].items.isEmpty, "Search Only apps should stay out of collections without their window")
    try expect(
        rows[1].items.map(\.name) == ["Calculator"],
        "an open Search Only app should be visible in the collection containing its window"
    )
}

func testSwitcherSearchOnlyWindowlessAppsRemainSearchOnly() throws {
    let configuration = DesktopConfiguration(id: UUID(), name: "First", assignments: [:])
    let calculator = SwitcherItem(
        id: "calculator",
        name: "Calculator",
        application: nil,
        launchURL: nil,
        iconPath: nil,
        collectionRole: .searchOnly
    )

    let rows = SwitcherSearchOnlyWindowPlanner.addingOpenItems(
        to: [SwitcherCollectionRow(configurationIndex: 0, configuration: configuration, items: [])],
        searchOnlyItems: [calculator],
        sortItems: { $0.name < $1.name }
    )

    try expect(rows[0].items.isEmpty, "windowless Search Only launchers should still require typed search")
}
