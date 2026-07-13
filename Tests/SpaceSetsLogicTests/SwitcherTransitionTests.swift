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
