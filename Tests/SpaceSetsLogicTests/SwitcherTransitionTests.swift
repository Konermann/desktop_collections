import Foundation

func testSwitcherTransitionRepairsOnlyMismatchedDisplays() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202),
        SwitcherDisplaySpaceTarget(displayID: "3", managedDisplayID: "M3", expectedSpaceID: 303)
    ]

    let mismatch = SwitcherSpaceTransitionPolicy.mismatchedDisplayIDs(
        targets: targets,
        activeSpaces: ["M1": 101, "M2": 999, "M3": 303]
    )

    try expect(mismatch == ["2"], "only the display on the wrong native Space should be repaired")
}

func testSwitcherTransitionRepairsDisplaysWithMissingMaps() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: nil, expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: nil),
        SwitcherDisplaySpaceTarget(displayID: "3", managedDisplayID: "M3", expectedSpaceID: 303)
    ]

    let mismatch = SwitcherSpaceTransitionPolicy.mismatchedDisplayIDs(
        targets: targets,
        activeSpaces: ["M2": 202, "M3": 303]
    )

    try expect(mismatch == ["1", "2"], "unverifiable displays should receive the collection shortcut")
}

func testSwitcherTransitionPreservesSelectedWindowDisplay() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202),
        SwitcherDisplaySpaceTarget(displayID: "3", managedDisplayID: "M3", expectedSpaceID: 303)
    ]
    let activeSpaces: [String: SpaceID] = ["M1": 101, "M2": 999, "M3": 888]
    let preserved = SwitcherSpaceTransitionPolicy.displayIDsShowingSelectedWindowOnWrongSpace(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 101, "M2": 202, "M3": 888],
        activeSpacesAfterActivation: activeSpaces,
        selectedWindowSpaceIDs: [999]
    )
    let mismatch = SwitcherSpaceTransitionPolicy.mismatchedDisplayIDs(
        targets: targets,
        activeSpaces: activeSpaces,
        excluding: preserved
    )

    try expect(preserved == ["2"], "the display showing the selected misplaced window should be preserved")
    try expect(mismatch == ["3"], "only other mismatched displays should receive collection shortcuts")
}

func testSwitcherTransitionUsesActivationChangeAsDisplayFallback() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202)
    ]
    let preserved = SwitcherSpaceTransitionPolicy.displayIDsShowingSelectedWindowOnWrongSpace(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 101, "M2": 202],
        activeSpacesAfterActivation: ["M1": 101, "M2": 999],
        selectedWindowSpaceIDs: []
    )

    try expect(preserved == ["2"], "activation should reveal the selected window display when window Spaces are unavailable")
}
