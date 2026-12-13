import Foundation

func testNativeDesktopOrderUsesManagedSpaceOrder() throws {
    let screenOrder = [display("2"), display("1"), display("3")]
    let nativeOrder = NativeDesktopOrder.displays(
        screenOrder,
        managedIdentifierByDisplayID: ["2": "A", "1": "C", "3": "B"],
        orderedManagedIdentifiers: ["A", "B", "C"]
    )

    try expect(
        nativeOrder.map(\.id) == ["2", "3", "1"],
        "native Desktop ranges should follow managed Spaces order rather than NSScreen order"
    )
}

func testNativeDesktopOrderMigratesOnlyGeneratedAssignments() throws {
    let screenOrder = [display("2"), display("1"), display("3")]
    let nativeOrder = [display("2"), display("3"), display("1")]
    var settings = AppSettings(
        selectedConfigurationID: nil,
        configurations: (0..<2).map { collectionIndex in
            DesktopConfiguration(
                id: UUID(),
                name: "Collection \(collectionIndex + 1)",
                assignments: SettingsStore.defaultAssignments(
                    displays: screenOrder,
                    collectionIndex: collectionIndex,
                    collectionCount: 2
                )
            )
        }
    )

    try expect(
        NativeDesktopOrder.realignGeneratedAssignments(
            &settings,
            to: nativeOrder
        ),
        "legacy generated assignments should migrate"
    )
    try expect(
        settings.configurations[0].assignments == ["2": 1, "3": 3, "1": 5],
        "migrated assignments should use native display ranges"
    )

    try expect(
        NativeDesktopOrder.realignGeneratedAssignments(
            &settings,
            to: [display("2"), display("1")]
        ),
        "generated assignments should compact after a display is removed"
    )
    try expect(
        settings.configurations[0].assignments == ["2": 1, "1": 3],
        "disconnected generated display assignments should be removed"
    )

    settings.configurations[0].assignments["1"] = 99
    try expect(
        !NativeDesktopOrder.realignGeneratedAssignments(
            &settings,
            to: screenOrder
        ),
        "custom assignments should never be rewritten automatically"
    )
    try expect(settings.configurations[0].assignments["1"] == 99, "custom assignments should remain intact")
}
