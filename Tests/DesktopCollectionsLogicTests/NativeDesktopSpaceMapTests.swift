import Foundation

private enum TestNativeSpaceKind {
    case user
    case fullscreen
}

private struct TestNativeSpace {
    var id: SpaceID
    var kind: TestNativeSpaceKind
}

private struct TestManagedDisplay {
    var identifier: String
    var spaces: [TestNativeSpace]
}

func testNativeDesktopSpaceMapUsesActualUserSpaceCounts() throws {
    let managedDisplays = [
        TestManagedDisplay(
            identifier: "A",
            spaces: [
                TestNativeSpace(id: 10, kind: .user),
                TestNativeSpace(id: 99, kind: .fullscreen),
                TestNativeSpace(id: 11, kind: .user)
            ]
        ),
        TestManagedDisplay(
            identifier: "B",
            spaces: [
                TestNativeSpace(id: 98, kind: .fullscreen),
                TestNativeSpace(id: 20, kind: .user),
                TestNativeSpace(id: 21, kind: .user),
                TestNativeSpace(id: 22, kind: .user)
            ]
        )
    ]
    let targets = [
        NativeDesktopSpaceMapTarget(
            displayID: "m2",
            managedDisplayIdentifier: "B",
            normalizedManagedDisplayIdentifier: "normalized-B"
        ),
        NativeDesktopSpaceMapTarget(
            displayID: "m1",
            managedDisplayIdentifier: "A",
            normalizedManagedDisplayIdentifier: "normalized-A"
        )
    ]

    let map = try NativeDesktopSpaceMapBuilder.make(
        managedDisplays: managedDisplays,
        targets: targets,
        displayIdentifier: { $0.identifier },
        spaces: { $0.spaces },
        spaceID: { $0.id },
        isUserSpace: { $0.kind == .user }
    )

    try expect(
        map.desktopSpaceIDByDisplayID == [
            "m1": [1: 10, 2: 11],
            "m2": [3: 20, 4: 21, 5: 22]
        ],
        "Desktop numbers should use cumulative actual user-Space counts and ignore fullscreen Spaces"
    )
    try expect(
        map.managedDisplayIDByDisplayID == [
            "m1": "normalized-A",
            "m2": "normalized-B"
        ],
        "the map should preserve normalized managed-display identifiers"
    )
}

func testNativeDesktopSpaceMapRejectsNonBijectiveDisplays() throws {
    let managedDisplays = [
        TestManagedDisplay(
            identifier: "stale",
            spaces: [TestNativeSpace(id: 1, kind: .user)]
        ),
        TestManagedDisplay(
            identifier: "A",
            spaces: [TestNativeSpace(id: 10, kind: .user)]
        )
    ]
    let target = NativeDesktopSpaceMapTarget(
        displayID: "m1",
        managedDisplayIdentifier: "A",
        normalizedManagedDisplayIdentifier: "normalized-A"
    )

    do {
        _ = try NativeDesktopSpaceMapBuilder.make(
            managedDisplays: managedDisplays,
            targets: [target],
            displayIdentifier: { $0.identifier },
            spaces: { $0.spaces },
            spaceID: { $0.id },
            isUserSpace: { $0.kind == .user }
        )
        throw TestFailure(description: "an unmatched native display should reject the complete candidate")
    } catch let error as NativeDesktopSpaceMapBuilder.BuildError {
        try expect(
            error == .unexpectedManagedDisplay("stale"),
            "an extra native display must not shift Desktop numbering for valid targets"
        )
    }

    do {
        _ = try NativeDesktopSpaceMapBuilder.make(
            managedDisplays: Array(managedDisplays.dropFirst()),
            targets: [target, NativeDesktopSpaceMapTarget(
                displayID: "m2",
                managedDisplayIdentifier: "A",
                normalizedManagedDisplayIdentifier: "normalized-A"
            )],
            displayIdentifier: { $0.identifier },
            spaces: { $0.spaces },
            spaceID: { $0.id },
            isUserSpace: { $0.kind == .user }
        )
        throw TestFailure(description: "two physical displays should not share one native display mapping")
    } catch let error as NativeDesktopSpaceMapBuilder.BuildError {
        try expect(
            error == .duplicateTargetManagedDisplayIdentifier("A"),
            "duplicate target mappings should be rejected explicitly"
        )
    }
}

func testNativeDesktopSpaceMapRejectsIncompleteTargets() throws {
    let managedDisplays = [
        TestManagedDisplay(
            identifier: "A",
            spaces: [TestNativeSpace(id: 10, kind: .user)]
        )
    ]
    let targets = [
        NativeDesktopSpaceMapTarget(
            displayID: "m2",
            managedDisplayIdentifier: "B",
            normalizedManagedDisplayIdentifier: "normalized-B"
        )
    ]

    do {
        _ = try NativeDesktopSpaceMapBuilder.make(
            managedDisplays: managedDisplays,
            targets: targets,
            displayIdentifier: { $0.identifier },
            spaces: { $0.spaces },
            spaceID: { $0.id },
            isUserSpace: { $0.kind == .user }
        )
        throw TestFailure(description: "an incomplete display map should fail")
    } catch let error as NativeDesktopSpaceMapBuilder.BuildError {
        try expect(
            error == .missingManagedDisplay(displayID: "m2", managedDisplayIdentifier: "B"),
            "the missing display should be identified precisely"
        )
    }
}
