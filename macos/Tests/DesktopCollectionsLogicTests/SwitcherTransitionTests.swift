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
    let plan = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 101, "M2": 202, "M3": 888],
        activeSpacesAfterActivation: activeSpaces,
        selectedWindowSpaceIDs: [999],
        focusedWindowDisplayID: "2"
    )

    try expect(plan.selectedWindowDisplayIDs == ["2"], "the focused misplaced window display should be preserved")
    try expect(plan.displayIDsToSwitch == ["3"], "only the other mismatched display should receive a shortcut")
    try expect(plan.movementBudgetConsumedDisplayIDs.isEmpty, "the unchanged third display still has its movement budget")
}

func testSwitcherTransitionUsesActivationChangeAsDisplayFallback() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202)
    ]
    let plan = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 101, "M2": 202],
        activeSpacesAfterActivation: ["M1": 101, "M2": 999],
        selectedWindowSpaceIDs: [],
        focusedWindowDisplayID: nil
    )

    try expect(plan.selectedWindowDisplayIDs == ["2"], "activation should reveal the selected window display when window Spaces are unavailable")
    try expect(plan.displayIDsToSwitch.isEmpty, "a display moved by activation must not receive another shortcut")
}

func testSwitcherTransitionConsumesUnexpectedMovementBudget() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202),
        SwitcherDisplaySpaceTarget(displayID: "3", managedDisplayID: "M3", expectedSpaceID: 303)
    ]
    let plan = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 999, "M2": 202, "M3": 777],
        activeSpacesAfterActivation: ["M1": 999, "M2": 888, "M3": 666],
        selectedWindowSpaceIDs: [888],
        focusedWindowDisplayID: "2"
    )

    try expect(plan.selectedWindowDisplayIDs == ["2"], "the focused window display should be selected")
    try expect(plan.displayIDsToSwitch == ["1"], "only an unchanged mismatched display may receive a shortcut")
    try expect(plan.movementBudgetConsumedDisplayIDs == ["3"], "an unexpectedly moved display must not move again")
}

func testSwitcherTransitionUsesOnlyFocusedAppWindowDisplay() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202)
    ]
    let plan = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 101, "M2": 999],
        activeSpacesAfterActivation: ["M1": 101, "M2": 999],
        selectedWindowSpaceIDs: [101, 999],
        focusedWindowDisplayID: "1"
    )

    try expect(plan.selectedWindowDisplayIDs.isEmpty, "a focused window already on the collection should not preserve another window's display")
    try expect(plan.displayIDsToSwitch == ["2"], "another visible app window must not block its display from switching")
}

func testSwitcherTransitionPreservesAmbiguousWindowDisplays() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202)
    ]
    let plan = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 999, "M2": 888],
        activeSpacesAfterActivation: ["M1": 999, "M2": 888],
        selectedWindowSpaceIDs: [999, 888],
        focusedWindowDisplayID: nil
    )

    try expect(plan.selectedWindowDisplayIDs == ["1", "2"], "ambiguous app-window displays should be preserved instead of guessed")
    try expect(plan.displayIDsToSwitch.isEmpty, "an ambiguous selected display must never be moved before refocusing")
}

func testSwitcherTransitionOrderUsesCollectionFirstForEverywhereAndAllDesktops() throws {
    try expect(
        SwitcherSpaceTransitionPolicy.transitionOrder(
            isAssignedToAllDesktops: true,
            isEverywhereApp: false
        ) == .switchCollectionThenActivate,
        "All Desktops apps should switch the collection before focusing the app"
    )
    try expect(
        SwitcherSpaceTransitionPolicy.transitionOrder(
            isAssignedToAllDesktops: false,
            isEverywhereApp: true
        ) == .switchCollectionThenActivate,
        "everywhere apps should switch the collection before focusing the app"
    )
    try expect(
        SwitcherSpaceTransitionPolicy.transitionOrder(
            isAssignedToAllDesktops: true,
            isEverywhereApp: true
        ) == .switchCollectionThenActivate,
        "apps marked both everywhere and All Desktops should switch the collection first"
    )
    try expect(
        SwitcherSpaceTransitionPolicy.transitionOrder(
            isAssignedToAllDesktops: false,
            isEverywhereApp: false
        ) == .activateThenRepairDisplays,
        "regular single-collection apps should keep the activate-then-repair transition order"
    )
}

func testSwitcherTransitionCollectionFirstSwitchesEveryMismatchedDisplay() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202),
        SwitcherDisplaySpaceTarget(displayID: "3", managedDisplayID: "M3", expectedSpaceID: 303)
    ]

    let plan = SwitcherSpaceTransitionPolicy.collectionFirstPlan(
        targets: targets,
        activeSpaces: ["M1": 999, "M2": 202, "M3": 888]
    )
    try expect(plan.displayIDsToSwitch == ["1", "3"], "every mismatched display should switch to the target collection")
    try expect(plan.selectedWindowDisplayIDs.isEmpty, "collection-first transitions must not hold any display on the old collection")
    try expect(plan.movementBudgetConsumedDisplayIDs.isEmpty, "no movement budget is consumed before switching")

    let fallbackPlan = SwitcherSpaceTransitionPolicy.collectionFirstPlan(
        targets: targets,
        activeSpaces: nil
    )
    try expect(fallbackPlan.displayIDsToSwitch == ["1", "2", "3"], "missing active-Space data should switch all displays")
}

func testSwitcherTransitionSwitchesDisplayWhenFocusedWindowIsAlsoOnExpectedSpace() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202)
    ]

    let sharedWindowPlan = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 999, "M2": 888],
        activeSpacesAfterActivation: ["M1": 999, "M2": 888],
        selectedWindowSpaceIDs: [999, 101],
        focusedWindowDisplayID: "1",
        focusedWindowSpaceIDs: [999, 101]
    )
    try expect(
        sharedWindowPlan.selectedWindowDisplayIDs.isEmpty,
        "a focused window already present on the target Space must not block its display from switching"
    )
    try expect(
        sharedWindowPlan.displayIDsToSwitch == ["1", "2"],
        "both displays should switch when the focused window spans the target Space"
    )

    let singleSpaceWindowPlan = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 999, "M2": 888],
        activeSpacesAfterActivation: ["M1": 999, "M2": 888],
        selectedWindowSpaceIDs: [999, 101],
        focusedWindowDisplayID: "1",
        focusedWindowSpaceIDs: [999]
    )
    try expect(
        singleSpaceWindowPlan.selectedWindowDisplayIDs == ["1"],
        "a focused window only on the old Space should still preserve its display"
    )
    try expect(
        singleSpaceWindowPlan.displayIDsToSwitch == ["2"],
        "only the other display should switch when the focused window is misplaced"
    )
}

func testSwitcherTransitionTreatsAllDesktopsWindowAsSwitchableInOneShotPlan() throws {
    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 101),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 202)
    ]

    let focusedPlan = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 999, "M2": 888],
        activeSpacesAfterActivation: ["M1": 999, "M2": 888],
        selectedWindowSpaceIDs: [999],
        focusedWindowDisplayID: "1",
        focusedWindowSpaceIDs: [999],
        treatsWindowAsPresentOnAllDesktops: true
    )
    try expect(focusedPlan.selectedWindowDisplayIDs.isEmpty, "All Desktops apps should not pin their display")
    try expect(focusedPlan.displayIDsToSwitch == ["1", "2"], "All Desktops apps should allow every display to switch")

    let unfocusedPlan = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 999, "M2": 888],
        activeSpacesAfterActivation: ["M1": 999, "M2": 888],
        selectedWindowSpaceIDs: [999],
        focusedWindowDisplayID: nil,
        treatsWindowAsPresentOnAllDesktops: true
    )
    try expect(unfocusedPlan.selectedWindowDisplayIDs.isEmpty, "All Desktops fallback should not pin any display")
    try expect(unfocusedPlan.displayIDsToSwitch == ["1", "2"], "All Desktops fallback should switch every display")
}
