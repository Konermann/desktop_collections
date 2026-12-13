import Foundation

func testSwitcherIconClickResolutionIgnoresStaleIndices() throws {
    let firstConfiguration = DesktopConfiguration(id: UUID(), name: "First", assignments: [:])
    let targetConfiguration = DesktopConfiguration(id: UUID(), name: "Target", assignments: [:])
    let clickedItem = item("clicked", "Clicked")
    let renderedRows = [
        SwitcherCollectionRow(
            configurationIndex: 0,
            configuration: firstConfiguration,
            items: [item("first", "First")]
        ),
        SwitcherCollectionRow(
            configurationIndex: 1,
            configuration: targetConfiguration,
            items: [item("old-zero", "Old Zero"), item("old-one", "Old One"), clickedItem]
        )
    ]
    let target = SwitcherIconClickTarget(
        rowConfigurationID: targetConfiguration.id,
        item: clickedItem
    )

    let currentRows = [renderedRows[1], renderedRows[0]]
    let currentSearchResults = [clickedItem, item("replacement", "Replacement")]
    let resolution = SwitcherIconClickResolver.resolve(
        target,
        rows: currentRows,
        targetRowItems: currentSearchResults
    )

    try expect(
        resolution == SwitcherIconClickResolution(rowIndex: 0, itemIndex: 0),
        "clicks should resolve the current row and item identities instead of their rendered numeric indices"
    )
}

func testSwitcherIconClickResolutionAbortsWhenIdentityDisappears() throws {
    let configuration = DesktopConfiguration(id: UUID(), name: "Target", assignments: [:])
    let clickedItem = item("clicked", "Clicked")
    let target = SwitcherIconClickTarget(
        rowConfigurationID: configuration.id,
        item: clickedItem
    )
    let rows = [SwitcherCollectionRow(
        configurationIndex: 0,
        configuration: configuration,
        items: [clickedItem]
    )]

    try expect(
        SwitcherIconClickResolver.resolve(
            target,
            rows: rows,
            targetRowItems: [item("replacement", "Replacement")]
        ) == nil,
        "a disappeared click target must not fall through to another item at the old index"
    )
    try expect(
        SwitcherIconClickResolver.resolve(target, rows: [], targetRowItems: [clickedItem]) == nil,
        "a disappeared row must abort the click"
    )
}

func testSwitcherIconClickResolutionPreservesRemoteSearchTarget() throws {
    let currentConfiguration = DesktopConfiguration(id: UUID(), name: "Current", assignments: [:])
    let remoteConfigurationID = UUID()
    let localItem = item("shared", "Shared")
    var remoteItem = localItem
    remoteItem.searchTargetConfigurationID = remoteConfigurationID
    let target = SwitcherIconClickTarget(
        rowConfigurationID: currentConfiguration.id,
        item: remoteItem
    )
    let rows = [SwitcherCollectionRow(
        configurationIndex: 0,
        configuration: currentConfiguration,
        items: [localItem]
    )]

    try expect(
        SwitcherIconClickResolver.resolve(
            target,
            rows: rows,
            targetRowItems: [localItem, remoteItem]
        ) == SwitcherIconClickResolution(rowIndex: 0, itemIndex: 1),
        "a remote search click should resolve the copy with the same search target"
    )
    try expect(
        SwitcherIconClickResolver.resolve(
            target,
            rows: rows,
            targetRowItems: [localItem]
        ) == nil,
        "a missing remote result must not silently activate the local copy with the same app identity"
    )
}
