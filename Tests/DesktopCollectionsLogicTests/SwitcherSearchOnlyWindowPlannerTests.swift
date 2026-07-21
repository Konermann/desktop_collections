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
        isAssignedToAllDesktops: false,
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
        isAssignedToAllDesktops: false,
        currentConfigurationID: currentID,
        orderedConfigurationIDs: [currentID, remoteID]
    )

    try expect(targetID == nil, "a Search Only window in the current collection should stay local and green")
}

func testSwitcherSearchOnlyAllDesktopsAppStaysLocal() throws {
    let currentID = UUID()
    let remoteID = UUID()

    let targetID = SwitcherSearchOnlyWindowPlanner.targetConfigurationID(
        for: [remoteID],
        isAssignedToAllDesktops: true,
        currentConfigurationID: currentID,
        orderedConfigurationIDs: [currentID, remoteID]
    )

    try expect(targetID == nil, "an app explicitly assigned to All Desktops should be treated as local")
}

func testSwitcherSearchOnlyAllDesktopsAccentRequiresOpenWindow() throws {
    let currentID = UUID()
    let remoteID = UUID()

    let openAccent = SwitcherSearchOnlyWindowPlanner.showsLocalOpenWindowAccent(
        openWindowConfigurationIDs: [remoteID],
        hasOpenNormalWindow: true,
        isAssignedToAllDesktops: true,
        currentConfigurationID: currentID
    )
    let windowlessAccent = SwitcherSearchOnlyWindowPlanner.showsLocalOpenWindowAccent(
        openWindowConfigurationIDs: [],
        hasOpenNormalWindow: false,
        isAssignedToAllDesktops: true,
        currentConfigurationID: currentID
    )

    try expect(openAccent, "an open All Desktops app should be green in every collection")
    try expect(!windowlessAccent, "a windowless All Desktops app should remain neutral")
}
