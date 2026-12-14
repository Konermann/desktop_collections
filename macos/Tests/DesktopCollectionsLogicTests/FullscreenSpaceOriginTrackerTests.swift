import Foundation

private func userSpace(_ id: SpaceID) -> ManagedSpaceDescriptor {
    ManagedSpaceDescriptor(id: id, isUserSpace: true, isFullscreenSpace: false)
}

private func fullscreenSpace(_ id: SpaceID) -> ManagedSpaceDescriptor {
    ManagedSpaceDescriptor(id: id, isUserSpace: false, isFullscreenSpace: true)
}

func testFullscreenTrackerMapsEndAppendedSpaceToLiveOrigin() throws {
    var tracker = FullscreenSpaceOriginTracker()
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 20,
            spaces: [userSpace(10), userSpace(20), userSpace(30)]
        )
    ])
    _ = tracker.resolveWindowSpaces(windowID: 500, rawSpaceIDs: [20])

    // Modern macOS often appends a newly created fullscreen Space at the end of the display's list.
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 99,
            spaces: [userSpace(10), userSpace(20), userSpace(30), fullscreenSpace(99)]
        )
    ])

    let sameWindow = tracker.resolveWindowSpaces(windowID: 500, rawSpaceIDs: [99])
    try expect(sameWindow.effectiveSpaceIDs == [20], "fullscreen window should resolve to its originating Desktop 2 Space")
    try expect(sameWindow.rawSpaceIDs == [99], "raw Space IDs should preserve the native fullscreen Space")
    try expect(sameWindow.fullscreenSpaceIDs == [99], "fullscreen Space IDs should be reported")

    // Even a brand-new fullscreen child/video window ID should map to Desktop 2.
    let childWindow = tracker.resolveWindowSpaces(windowID: 501, rawSpaceIDs: [99])
    try expect(childWindow.effectiveSpaceIDs == [20], "new fullscreen window ID should inherit the fullscreen Space origin")
    try expect(tracker.originUserSpace(forFullscreenSpaceID: 99) == 20, "origin lookup should return Desktop 2")
}

func testFullscreenTrackerLiveOriginBeatsStaleWindowHistoryAndSurvivesRevisit() throws {
    var tracker = FullscreenSpaceOriginTracker()
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 10,
            spaces: [userSpace(10), userSpace(20), userSpace(30)]
        )
    ])
    // Window was earlier observed on Desktop 1.
    _ = tracker.resolveWindowSpaces(windowID: 500, rawSpaceIDs: [10])

    // User moved to Desktop 2 and entered fullscreen there before another snapshot ran.
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 20,
            spaces: [userSpace(10), userSpace(20), userSpace(30)]
        )
    ])
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 99,
            spaces: [userSpace(10), userSpace(20), userSpace(30), fullscreenSpace(99)]
        )
    ])

    let resolution = tracker.resolveWindowSpaces(windowID: 500, rawSpaceIDs: [99])
    try expect(resolution.effectiveSpaceIDs == [20], "live active-Space origin should beat stale window history")

    // Switching to Desktop 1 and back to fullscreen 99 must not overwrite 99's origin with 10.
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 10,
            spaces: [userSpace(10), userSpace(20), userSpace(30), fullscreenSpace(99)]
        )
    ])
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 99,
            spaces: [userSpace(10), userSpace(20), userSpace(30), fullscreenSpace(99)]
        )
    ])
    try expect(tracker.originUserSpace(forFullscreenSpaceID: 99) == 20, "revisiting fullscreen from Desktop 1 must keep Desktop 2")

    // Exiting fullscreen prunes 99 and restores normal Space resolution.
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 20,
            spaces: [userSpace(10), userSpace(20), userSpace(30)]
        )
    ])
    try expect(tracker.originUserSpace(forFullscreenSpaceID: 99) == nil, "closed fullscreen Space should be pruned")
    let afterExit = tracker.resolveWindowSpaces(windowID: 500, rawSpaceIDs: [20])
    try expect(afterExit.effectiveSpaceIDs == [20] && afterExit.fullscreenSpaceIDs.isEmpty, "normal window after exit should have no fullscreen Spaces")
}

func testFullscreenTrackerPreexistingSpaceUsesDisplayOrderAndIsNotOverwritten() throws {
    var tracker = FullscreenSpaceOriginTracker()
    // App launched while fullscreen Space 99 already existed next to Desktop 2.
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 99,
            spaces: [userSpace(10), userSpace(20), fullscreenSpace(99), userSpace(30)]
        )
    ])
    try expect(tracker.originUserSpace(forFullscreenSpaceID: 99) == 20, "pre-existing fullscreen Space should use nearest preceding user Space")

    // Later switching to Desktop 1 and returning to 99 must not falsely rebind 99 to Desktop 1.
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 10,
            spaces: [userSpace(10), userSpace(20), fullscreenSpace(99), userSpace(30)]
        )
    ])
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 99,
            spaces: [userSpace(10), userSpace(20), fullscreenSpace(99), userSpace(30)]
        )
    ])
    try expect(tracker.originUserSpace(forFullscreenSpaceID: 99) == 20, "pre-existing fullscreen Space must not be rebound on revisit")

    // Leading fullscreen Space before any user Space falls back to the first following user Space.
    var leadingTracker = FullscreenSpaceOriginTracker()
    leadingTracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 98,
            spaces: [fullscreenSpace(98), userSpace(10), userSpace(20)]
        )
    ])
    try expect(leadingTracker.originUserSpace(forFullscreenSpaceID: 98) == 10, "leading fullscreen Space should fall back to nearest following user Space")
}

func testFullscreenWindowStaysInCollectionRowViaKnownWindowsAndEverywherePlanner() throws {
    var tracker = FullscreenSpaceOriginTracker()
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 20,
            spaces: [userSpace(10), userSpace(20)]
        )
    ])
    _ = tracker.resolveWindowSpaces(windowID: 500, rawSpaceIDs: [20])
    tracker.observeManagedDisplays([
        ManagedDisplaySpaceDescriptor(
            displayIdentifier: "D1",
            currentSpaceID: 99,
            spaces: [userSpace(10), userSpace(20), fullscreenSpace(99)]
        )
    ])

    let knownWindows = SwitcherKnownWindowsBuilder.make(
        ids: [500],
        spaceIDsForWindowID: { _ in [99] },
        resolveWindowSpaces: { windowID, rawSpaces in
            tracker.resolveWindowSpaces(windowID: windowID, rawSpaceIDs: rawSpaces)
        }
    )
    try expect(knownWindows.spaceIDs == [20], "effective window Space IDs should map fullscreen to Collection 2")
    try expect(knownWindows.rawSpaceIDs == [99], "raw window Space IDs should keep the fullscreen Space")
    try expect(knownWindows.fullscreenSpaceIDsByWindowID[500] == [99], "fullscreen Space map should record the fullscreen window")

    let model = makeModel(
        mode: .separateTopRow,
        collectionApps: ["__every__": [known("firefox", "Firefox")]],
        runningItems: [runningItem(id: "firefox", name: "Firefox")]
    )
    let firefoxKey = model.everywhereItems[0].dedupeKey
    let plan = SwitcherEverywhereWindowPlanner.plan(
        rows: model.rows,
        everywhereItems: model.everywhereItems,
        windowPerCollectionItemKeys: [firefoxKey],
        openWindowItemKeys: [firefoxKey],
        windowSpaceIDsByItemKey: [firefoxKey: knownWindows.spaceIDs],
        targetSpaceIDsByConfigurationID: [
            model.rows[1].configuration.id: [10],
            model.rows[2].configuration.id: [20]
        ],
        sortItems: { $0.name < $1.name }
    )
    try expect(!plan.rows[1].items.contains(where: { $0.name == "Firefox" }), "Collection 1 must not claim Collection 2's fullscreen Firefox")
    try expect(plan.rows[2].items.contains(where: { $0.name == "Firefox" }), "Collection 2 must keep fullscreen Firefox in its row")
}

func testCollectionWindowPolicyRespectsActiveFullscreenSpaceWhenReusing() throws {
    let displays = [
        DisplayInfo(id: "1", name: "Main", frame: .zero),
        DisplayInfo(id: "2", name: "Side", frame: .zero)
    ]
    let configuration = DesktopConfiguration(
        id: UUID(),
        name: "Collection 2",
        assignments: ["1": 2, "2": 5]
    )
    let managedByDisplay = ["1": "M1", "2": "M2"]
    let spacesByDisplay: [String: [Int: SpaceID]] = [
        "1": [1: 10, 2: 20],
        "2": [4: 40, 5: 50]
    ]
    let originLookup: (SpaceID) -> SpaceID? = { $0 == 99 ? 20 : nil }

    let displaysToSwitch = CollectionWindowPolicy.displaysToSwitch(
        displays: displays,
        configuration: configuration,
        activeSpaces: ["M1": 99, "M2": 40],
        managedDisplayIDByDisplayID: managedByDisplay,
        desktopSpaceIDByDisplayID: spacesByDisplay,
        allowedFullscreenSpaceIDs: [99],
        originUserSpaceForFullscreenSpace: originLookup
    )
    try expect(displaysToSwitch.map(\.id) == ["2"], "Display 1 already on the app's fullscreen Space should not be switched away")

    let activeBeforeSideSwitches = CollectionWindowPolicy.isConfigurationActive(
        displays: displays,
        configuration: configuration,
        activeSpaces: ["M1": 99, "M2": 40],
        managedDisplayIDByDisplayID: managedByDisplay,
        desktopSpaceIDByDisplayID: spacesByDisplay,
        allowedFullscreenSpaceIDs: [99],
        originUserSpaceForFullscreenSpace: originLookup
    )
    try expect(!activeBeforeSideSwitches, "configuration is not active until the other display reaches Desktop 5")

    let activeAfterSideSwitches = CollectionWindowPolicy.isConfigurationActive(
        displays: displays,
        configuration: configuration,
        activeSpaces: ["M1": 99, "M2": 50],
        managedDisplayIDByDisplayID: managedByDisplay,
        desktopSpaceIDByDisplayID: spacesByDisplay,
        allowedFullscreenSpaceIDs: [99],
        originUserSpaceForFullscreenSpace: originLookup
    )
    try expect(activeAfterSideSwitches, "configuration should count as active when Display 1 is on the allowed fullscreen Space and Display 2 is on Desktop 5")

    let createWindowDisplays = CollectionWindowPolicy.displaysToSwitch(
        displays: displays,
        configuration: configuration,
        activeSpaces: ["M1": 99, "M2": 50],
        managedDisplayIDByDisplayID: managedByDisplay,
        desktopSpaceIDByDisplayID: spacesByDisplay,
        allowedFullscreenSpaceIDs: [],
        originUserSpaceForFullscreenSpace: originLookup
    )
    try expect(createWindowDisplays.map(\.id) == ["1", "2"], "creating a new window must still switch off fullscreen Spaces")
}

func testFullscreenSwitchTargetsFullscreenSpaceInsteadOfCollectionDesktop() throws {
    let displays = [
        DisplayInfo(id: "1", name: "Primary", frame: CGRect(x: 0, y: 0, width: 1512, height: 982)),
        DisplayInfo(id: "2", name: "Secondary", frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080))
    ]
    let configuration = DesktopConfiguration(
        id: UUID(),
        name: "Work",
        assignments: ["1": 2, "2": 5]
    )
    let managedByDisplay = ["1": "M1", "2": "M2"]
    let spacesByDisplay: [String: [Int: SpaceID]] = [
        "1": [1: 10, 2: 20],
        "2": [4: 40, 5: 50]
    ]
    let knownWindows = SwitcherKnownWindows(
        ids: [501],
        spaceIDs: [20],
        spaceIDsByWindowID: [501: [20]],
        rawSpaceIDsByWindowID: [501: [99]],
        fullscreenSpaceIDsByWindowID: [501: [99]],
        isComplete: true
    )

    let fsPlan = CollectionWindowPolicy.fullscreenTargetPlan(
        displays: displays,
        configuration: configuration,
        desktopSpaceIDByDisplayID: spacesByDisplay,
        knownWindows: knownWindows
    )
    try expect(
        fsPlan.fullscreenSpaceIDByDisplayID == ["1": 99] && fsPlan.fullscreenWindowIDs == [501],
        "a collection whose only matching window on Display 1 is fullscreen should target that fullscreen Space directly"
    )

    // Coming from Desktop 1 (Space 10) on Display 1 and Desktop 4 (Space 40) on Display 2:
    // Display 1 must NOT be switched to Desktop 2 (Space 20); only Display 2 switches to Desktop 5.
    let displaysToSwitch = CollectionWindowPolicy.displaysToSwitch(
        displays: displays,
        configuration: configuration,
        activeSpaces: ["M1": 10, "M2": 40],
        managedDisplayIDByDisplayID: managedByDisplay,
        desktopSpaceIDByDisplayID: spacesByDisplay,
        allowedFullscreenSpaceIDs: fsPlan.allFullscreenSpaceIDs,
        targetFullscreenSpaceIDByDisplayID: fsPlan.fullscreenSpaceIDByDisplayID,
        originUserSpaceForFullscreenSpace: { $0 == 99 ? 20 : nil }
    )
    try expect(
        displaysToSwitch.map(\.id) == ["2"],
        "switching to a fullscreen app from another desktop must not switch the fullscreen app's display to the regular collection desktop"
    )

    let activeOnDesktop = CollectionWindowPolicy.isConfigurationActive(
        displays: displays,
        configuration: configuration,
        activeSpaces: ["M1": 20, "M2": 50],
        managedDisplayIDByDisplayID: managedByDisplay,
        desktopSpaceIDByDisplayID: spacesByDisplay,
        allowedFullscreenSpaceIDs: fsPlan.allFullscreenSpaceIDs,
        targetFullscreenSpaceIDByDisplayID: fsPlan.fullscreenSpaceIDByDisplayID,
        originUserSpaceForFullscreenSpace: { $0 == 99 ? 20 : nil }
    )
    try expect(!activeOnDesktop, "targeting fullscreen Space 99 must not count Display 1's regular Desktop 2 as active")

    let activeOnFullscreen = CollectionWindowPolicy.isConfigurationActive(
        displays: displays,
        configuration: configuration,
        activeSpaces: ["M1": 99, "M2": 50],
        managedDisplayIDByDisplayID: managedByDisplay,
        desktopSpaceIDByDisplayID: spacesByDisplay,
        allowedFullscreenSpaceIDs: fsPlan.allFullscreenSpaceIDs,
        targetFullscreenSpaceIDByDisplayID: fsPlan.fullscreenSpaceIDByDisplayID,
        originUserSpaceForFullscreenSpace: { $0 == 99 ? 20 : nil }
    )
    try expect(activeOnFullscreen, "targeting fullscreen Space 99 should become active once Display 1 reaches Space 99 and Display 2 reaches Desktop 5")

    try expect(
        SwitcherSpaceTransitionPolicy.transitionOrder(
            isAssignedToAllDesktops: true,
            isEverywhereApp: true,
            hasTargetFullscreenSpace: true
        ) == .activateThenRepairDisplays,
        "an Everywhere or All Desktops app in fullscreen must activate its fullscreen Space rather than switching to the regular desktop first"
    )

    let targets = [
        SwitcherDisplaySpaceTarget(displayID: "1", managedDisplayID: "M1", expectedSpaceID: 20),
        SwitcherDisplaySpaceTarget(displayID: "2", managedDisplayID: "M2", expectedSpaceID: 50)
    ]
    let oneShot = SwitcherSpaceTransitionPolicy.oneShotPlan(
        targets: targets,
        activeSpacesBeforeActivation: ["M1": 10, "M2": 40],
        activeSpacesAfterActivation: ["M1": 10, "M2": 40],
        selectedWindowSpaceIDs: [99],
        focusedWindowDisplayID: nil,
        focusedWindowSpaceIDs: nil,
        targetFullscreenSpaceIDByDisplayID: ["1": 99]
    )
    try expect(
        oneShot.displayIDsToSwitch == ["2"] && oneShot.selectedWindowDisplayIDs == ["1"],
        "one-shot transition must never switch a fullscreen-targeted display back to the collection desktop even if focus metadata is pending"
    )
}
