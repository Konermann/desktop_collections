import Foundation

private func linkPlan(
    _ processState: LinkProcessState,
    usesCollectionWindows: Bool = true,
    showsOtherCollection: Bool = false
) -> LinkDeliveryStep {
    LinkDeliveryPipelinePolicy.plan(
        processState: processState,
        usesCollectionWindows: usesCollectionWindows,
        showsOtherCollection: showsOtherCollection
    )
}

private func running(
    hasAnyNormalWindow: Bool? = true,
    visible: Set<WindowID>? = [],
    inCollection: Set<WindowID> = [],
    inOtherCollections: Set<WindowID> = [],
    presence: SwitcherCollectionWindowPresence = .absent
) -> LinkProcessState {
    .running(
        LinkWindowSnapshot(
            hasAnyNormalWindow: hasAnyNormalWindow,
            visibleWindowIDs: visible,
            collectionWindowIDs: inCollection,
            otherCollectionWindowIDs: inOtherCollections,
            windowPresence: presence
        )
    )
}

func testLinksStartTheRightCopyOfAnApp() throws {
    func strategy(
        isParallShortcut: Bool = false,
        isBrowser: Bool = true,
        hasRunningCopy: Bool = false,
        requiresExactInstance: Bool = false
    ) -> LinkLaunchStrategy {
        LinkDeliveryPipelinePolicy.launchStrategy(
            isParallShortcut: isParallShortcut,
            isBrowser: isBrowser,
            hasRunningCopy: hasRunningCopy,
            requiresExactInstance: requiresExactInstance
        )
    }
    try expect(strategy() == .openLinks(createsNewInstance: false), "macOS starts an app and hands it the links")
    try expect(
        strategy(hasRunningCopy: true) == .openLinks(createsNewInstance: true),
        "macOS would hand the link to a Parall copy that already runs the same bundle"
    )
    try expect(
        strategy(requiresExactInstance: true) == .openLinks(createsNewInstance: true),
        "an app that is stored by its path must not be replaced by another one"
    )
    try expect(strategy(isParallShortcut: true) == .arguments, "a browser copy reads the link from its arguments")
    try expect(
        strategy(isParallShortcut: true, isBrowser: false) == .startThenDeliver,
        "an editor would take the link in its arguments for a file"
    )
}

func testLinkDeliveryPlanLaunchingAndZeroWindowRunningProcesses() throws {
    try expect(linkPlan(.notRunning) == .launch, "a browser that does not run is started with the link")
    try expect(
        linkPlan(.launching) == .deliver,
        "a browser that starts right now gets the link when it is ready, not a second window"
    )
    try expect(
        linkPlan(running(), usesCollectionWindows: false) == .deliver,
        "a browser with the same windows for all collections decides itself where a link opens"
    )
    try expect(
        linkPlan(running(hasAnyNormalWindow: false)) == .deliver,
        "a running browser without a window opens one for the link"
    )
}

func testLinkDeliveryPlanCollectionWindowSelectionAndCreation() throws {
    try expect(
        linkPlan(running(visible: [10, 20], inCollection: [20, 30], presence: .present)) ==
            .focusWindowThenDeliver(targetWindowIDs: [20]),
        "a visible window belonging to the selected collection should be focused before URL delivery"
    )
    try expect(
        linkPlan(running(visible: [55], inCollection: [10], presence: .present)) ==
            .focusWindowThenDeliver(targetWindowIDs: [55]),
        "a visible browser window on a desktop without a collection should be reused before jumping Spaces"
    )
    try expect(
        linkPlan(running(inCollection: [42], presence: .present)) == .focusWindowThenDeliver(targetWindowIDs: [42]),
        "a collection window on another Space should be focused and verified before URL delivery"
    )
    try expect(
        linkPlan(running()) == .createCollectionWindowThenDeliver,
        "a running collection browser with windows only on other Spaces should create a new collection window"
    )
    try expect(
        linkPlan(running(hasAnyNormalWindow: nil, presence: .unknown)) == .createCollectionWindowThenDeliver,
        "unknown non-visible window presence should still create a new window instead of stealing another Space's window"
    )
}

func testLinksStayOutOfOtherCollections() throws {
    // Another display shows another collection, or an earlier link has led there.
    func plan(_ processState: LinkProcessState, usesCollectionWindows: Bool = true) -> LinkDeliveryStep {
        linkPlan(processState, usesCollectionWindows: usesCollectionWindows, showsOtherCollection: true)
    }
    try expect(
        plan(running(visible: [7], inOtherCollections: [7])) == .switchToCollectionThenDeliver,
        "a window of another collection should not get the link, even if it is the only visible one"
    )
    try expect(
        plan(running(visible: [7], inCollection: [42], inOtherCollections: [7], presence: .present)) ==
            .switchToCollectionThenDeliver,
        "a hidden window of the collection should come first"
    )
    try expect(
        plan(running(visible: [7, 20], inCollection: [20], inOtherCollections: [7], presence: .present)) ==
            .focusWindowThenDeliver(targetWindowIDs: [20]),
        "with a visible window of the collection, no desktop has to change"
    )
    try expect(
        plan(running(visible: [7, 55], inOtherCollections: [7])) == .focusWindowThenDeliver(targetWindowIDs: [55]),
        "a window on a desktop without a collection can be used"
    )
    try expect(
        plan(running(hasAnyNormalWindow: false)) == .switchToCollectionThenDeliver,
        "the first window should open in the collection of the link"
    )
    try expect(plan(.notRunning) == .switchToCollectionThenDeliver, "a browser should start in the collection of the link")
    try expect(plan(.launching) == .deliver, "nobody knows yet where a starting browser opens its window")
    try expect(
        plan(.notRunning, usesCollectionWindows: false) == .launch &&
            plan(running(visible: [7], inOtherCollections: [7]), usesCollectionWindows: false) == .deliver,
        "a browser with the same windows for all collections should not change a desktop"
    )
}

func testAppleEventStatusClassificationAndRetryBackoff() throws {
    try expect(
        LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
            transportStatus: 0,
            replyErrorNumber: nil,
            isTerminated: false,
            isFinishedLaunching: true
        ) == .delivered,
        "zero transport status with no reply error should count as delivered"
    )
    try expect(
        LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
            transportStatus: 0,
            replyErrorNumber: -1708,
            isTerminated: false,
            isFinishedLaunching: true
        ) == .retryNotReady,
        "errAEEventNotHandled inside the AppleEvent reply descriptor must trigger a readiness retry"
    )
    try expect(
        LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
            transportStatus: -609,
            replyErrorNumber: nil,
            isTerminated: false,
            isFinishedLaunching: true
        ) == .retryNotReady,
        "connectionInvalid while the process is alive should retry"
    )
    try expect(
        LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
            transportStatus: -609,
            replyErrorNumber: nil,
            isTerminated: true,
            isFinishedLaunching: true
        ) == .processTerminated,
        "connectionInvalid on a terminated process should trigger cold relaunch"
    )
    try expect(
        LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
            transportStatus: -600,
            replyErrorNumber: nil,
            isTerminated: false,
            isFinishedLaunching: true
        ) == .processTerminated,
        "procNotFound must classify as processTerminated"
    )
    for status in [OSStatus(-1743), -1744] {
        try expect(
            LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
                transportStatus: status,
                replyErrorNumber: nil,
                isTerminated: false,
                isFinishedLaunching: true
            ) == .notPermitted,
            "a missing Automation permission should lead to another way of opening the link"
        )
    }
    try expect(
        LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
            transportStatus: -1712,
            replyErrorNumber: nil,
            isTerminated: false,
            isFinishedLaunching: false
        ) == .retryNotReady,
        "timeout before app finished launching should retry"
    )
    try expect(
        LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
            transportStatus: -1712,
            replyErrorNumber: nil,
            isTerminated: false,
            isFinishedLaunching: true
        ) == .unanswered,
        "timeout after app finished launching must not blindly resend and duplicate tabs"
    )
    try expect(
        LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
            transportStatus: -50,
            replyErrorNumber: nil,
            isTerminated: false,
            isFinishedLaunching: true
        ) == .failed(-50),
        "unexpected OSStatus errors should fail fast with the status code"
    )

    let delays = (0...5).map(LinkDeliveryPipelinePolicy.appleEventRetryDelay)
    try expect(delays[0] < delays[1] && delays[1] < delays[2] && delays[4] == 0.30 && delays[5] == 0.30,
               "retry backoff should increase smoothly and cap at 300ms")
}

func testLinksDoNotWaitForAPermissionDialog() throws {
    func transport(_ permission: AutomationPermission, canUseWorkspace: Bool = true) -> LinkTransport {
        LinkDeliveryPipelinePolicy.transport(permission: permission, canUseWorkspace: canUseWorkspace)
    }
    try expect(transport(.granted) == .appleEvent, "with the permission, the link goes to the exact process")
    try expect(transport(.undecided) == .workspace, "without an answer, macOS should not have to ask")
    try expect(transport(.denied) == .workspace, "a refused permission should not cost a link")
    try expect(
        transport(.granted, canUseWorkspace: false) == .appleEvent,
        "the permission leads to the right one of two copies"
    )
    try expect(
        transport(.undecided, canUseWorkspace: false) == .askForPermission,
        "with two copies of an app, only the permission leads to the right one"
    )
    try expect(
        transport(.denied, canUseWorkspace: false) == .unavailable,
        "a link should not open in the wrong copy, but in the previous browser"
    )
}

func testNewWindowSelectionHandlesCollectionVisibleAndFullscreenGrace() throws {
    let strictMiss = LinkDeliveryPipelinePolicy.selectNewWindowIDs(
        existingWindowIDs: [10],
        collectionWindowIDs: [10],
        visibleWindowIDs: [10, 99],
        allWindowIDs: [10, 99],
        matchScope: .collectionOnly,
        elapsed: 0.5
    )
    try expect(strictMiss.isEmpty, "collectionOnly scope must ignore new windows outside the target collection")

    let mismatchedVisibleHit = LinkDeliveryPipelinePolicy.selectNewWindowIDs(
        existingWindowIDs: [10],
        collectionWindowIDs: [],
        visibleWindowIDs: [55441],
        allWindowIDs: [10, 55441],
        matchScope: .collectionOrVisible,
        elapsed: 0.05
    )
    try expect(
        mismatchedVisibleHit == [55441],
        "collectionOrVisible scope must immediately detect a newly visible window even when active Space differs from selected collection"
    )

    let collectionBeatsVisible = LinkDeliveryPipelinePolicy.selectNewWindowIDs(
        existingWindowIDs: [10],
        collectionWindowIDs: [77],
        visibleWindowIDs: [88],
        allWindowIDs: [10, 77, 88],
        matchScope: .collectionOrVisible,
        elapsed: 0.05
    )
    try expect(
        collectionBeatsVisible == [77],
        "a new window inside the target collection must beat other new visible windows"
    )

    let fullscreenBeforeGrace = LinkDeliveryPipelinePolicy.selectNewWindowIDs(
        existingWindowIDs: [10],
        collectionWindowIDs: [],
        visibleWindowIDs: [],
        allWindowIDs: [10, 123],
        matchScope: .collectionOrVisible,
        elapsed: 0.1
    )
    try expect(
        fullscreenBeforeGrace.isEmpty,
        "off-screen new windows should wait for the brief grace period before fallback acceptance"
    )

    let fullscreenAfterGrace = LinkDeliveryPipelinePolicy.selectNewWindowIDs(
        existingWindowIDs: [10],
        collectionWindowIDs: [],
        visibleWindowIDs: [],
        allWindowIDs: [10, 123],
        matchScope: .collectionOrVisible,
        elapsed: 0.4
    )
    try expect(
        fullscreenAfterGrace == [123],
        "off-screen new windows (e.g. spawned while source app is fullscreen) should be accepted after the grace delay"
    )

    try expect(
        LinkDeliveryPipelinePolicy.pollInterval(elapsed: 0.1) < LinkDeliveryPipelinePolicy.pollInterval(elapsed: 1.0),
        "adaptive polling should start fast and relax for slow launches"
    )
    try expect(
        !LinkDeliveryPipelinePolicy.shouldEscalateNewWindowCommand(
            primaryMethod: .accessibilityMenuBar,
            hasEscalated: false,
            elapsed: 0.2
        ),
        "escalation must not fire before the grace window"
    )
    try expect(
        LinkDeliveryPipelinePolicy.shouldEscalateNewWindowCommand(
            primaryMethod: .accessibilityMenuBar,
            hasEscalated: false,
            elapsed: 2.1
        ),
        "accessibility menu bar command should escalate once to private shortcut after grace delay"
    )
    try expect(
        !LinkDeliveryPipelinePolicy.shouldEscalateNewWindowCommand(
            primaryMethod: .privateShortcut,
            hasEscalated: false,
            elapsed: 0.9
        ),
        "privateShortcut primary command must not escalate again"
    )
}

func testApplicationMenuCommandPolicyMatchesNewWindowAcrossLocalesAndApps() throws {
    try expect(
        ApplicationMenuCommandPolicy.isNewWindowMenuItem(
            title: "Neues Fenster",
            commandChar: "N",
            commandModifiers: ApplicationMenuCommandPolicy.menuNoModifiers,
            enabled: true,
            expectedShortcut: .commandN
        ),
        "localized Cmd+N New Window menu item should match"
    )
    try expect(
        !ApplicationMenuCommandPolicy.isNewWindowMenuItem(
            title: "New Incognito Window",
            commandChar: "N",
            commandModifiers: ApplicationMenuCommandPolicy.menuShiftModifier,
            enabled: true,
            expectedShortcut: .commandN
        ),
        "Cmd+Shift+N private/incognito window must never match standard Cmd+N"
    )
    try expect(
        !ApplicationMenuCommandPolicy.isNewWindowMenuItem(
            title: "New Private Window",
            commandChar: "N",
            commandModifiers: ApplicationMenuCommandPolicy.menuNoModifiers,
            enabled: true,
            expectedShortcut: .commandN
        ),
        "private window titles must be rejected even if shortcut metadata matches"
    )
    try expect(
        ApplicationMenuCommandPolicy.isNewWindowMenuItem(
            title: "New Window",
            commandChar: "N",
            commandModifiers: ApplicationMenuCommandPolicy.menuShiftModifier,
            enabled: true,
            expectedShortcut: .commandShiftN
        ),
        "VS Code Cmd+Shift+N New Window item should match"
    )
    try expect(
        !ApplicationMenuCommandPolicy.isNewWindowMenuItem(
            title: "New File...",
            commandChar: "N",
            commandModifiers: ApplicationMenuCommandPolicy.menuNoModifiers,
            enabled: true,
            expectedShortcut: .commandShiftN
        ),
        "VS Code Cmd+N New File item must not match New Window"
    )
    try expect(
        !ApplicationMenuCommandPolicy.isNewWindowMenuItem(
            title: "New Window",
            commandChar: "N",
            commandModifiers: ApplicationMenuCommandPolicy.menuNoModifiers,
            enabled: false,
            expectedShortcut: .commandN
        ),
        "disabled menu items must not be triggered"
    )
    try expect(
        ApplicationMenuCommandPolicy.isNewWindowMenuItem(
            title: "新規ウインドウ",
            commandChar: nil,
            commandModifiers: nil,
            enabled: true,
            expectedShortcut: .commandN
        ),
        "exact localized New Window title should match when shortcut metadata is omitted"
    )
    try expect(
        CollectionWindowPolicy.newWindowShortcut(
            bundleIdentifier: "com.vscodium",
            appName: "VSCodium"
        ) == .commandShiftN &&
            CollectionWindowPolicy.newWindowShortcut(
                bundleIdentifier: "com.todesktop.230313mzl4w4u92",
                appName: "Cursor"
            ) == .commandShiftN,
        "VSCodium and Cursor should use Command+Shift+N for New Window"
    )
}
