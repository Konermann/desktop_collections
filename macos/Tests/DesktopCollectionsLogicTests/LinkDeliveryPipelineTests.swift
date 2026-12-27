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
    let strategy = LinkDeliveryPipelinePolicy.launchStrategy
    try expect(strategy(false, true) == .openLinks, "macOS starts an app and hands it the links")
    try expect(strategy(true, true) == .arguments, "a browser copy reads the link from its arguments")
    try expect(strategy(true, false) == .startThenDeliver, "an editor would take the link in its arguments for a file")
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

private struct TestMenuItem {
    var title: String
    var key: String?
    var modifiers = ApplicationMenuCommandPolicy.menuNoModifiers
    var isEnabled = true
    var submenu: [TestMenuItem]?
}

/// What the app would choose in a menu for a new window.
private func newWindowItem(_ items: [TestMenuItem], _ shortcut: CollectionWindowShortcut = .commandN) -> String? {
    ApplicationMenuCommandPolicy.newWindowItem(
        in: items,
        shortcut: shortcut,
        describe: {
            MenuEntry(title: $0.title, commandChar: $0.key, commandModifiers: $0.modifiers, isEnabled: $0.isEnabled)
        },
        submenu: { $0.submenu }
    )?.title
}

func testApplicationMenuCommandPolicyMatchesNewWindowAcrossLocalesAndApps() throws {
    let shift = ApplicationMenuCommandPolicy.menuShiftModifier
    let chrome = [
        TestMenuItem(title: "Neuer Tab", key: "T"),
        TestMenuItem(title: "Neues Inkognitofenster", key: "N", modifiers: shift),
        TestMenuItem(title: "Neues Fenster", key: "N")
    ]
    try expect(newWindowItem(chrome) == "Neues Fenster", "the window should not be a private one")
    try expect(
        newWindowItem([TestMenuItem(title: "Nowe okno", key: "N")]) == "Nowe okno",
        "the shortcut finds the command in every language"
    )
    try expect(
        newWindowItem([TestMenuItem(title: "New Private Window", key: "N")]) == nil,
        "a private window is never right, even with the usual shortcut"
    )
    try expect(
        newWindowItem([TestMenuItem(title: "New Editor Window", key: "N")]) == "New Editor Window",
        "a word may contain the name of another kind of window"
    )
    try expect(
        newWindowItem([TestMenuItem(title: "New Window", key: "N", isEnabled: false)]) == nil,
        "a command that is not available cannot be used"
    )
    try expect(
        newWindowItem([TestMenuItem(title: "新規ウインドウ"), TestMenuItem(title: "New Tab", key: "T")]) == "新規ウインドウ",
        "a known title is enough if the app does not tell the shortcut"
    )

    let editor = [
        TestMenuItem(title: "New File...", key: "N"),
        TestMenuItem(title: "New Window", key: "N", modifiers: shift)
    ]
    try expect(newWindowItem(editor, .commandShiftN) == "New Window", "in editors, Command+N makes a new file")
    let shortcut = CollectionWindowPolicy.newWindowShortcut
    try expect(
        shortcut("com.vscodium", "VSCodium") == .commandShiftN &&
            shortcut("com.todesktop.230313mzl4w4u92", "Cursor") == .commandShiftN,
        "VSCodium and Cursor use the shortcut of Visual Studio Code"
    )
}

func testNewWindowIsFoundInTheProfileMenuOfSafari() throws {
    func safari(_ title: String, _ profiles: [TestMenuItem]) -> [TestMenuItem] {
        [
            TestMenuItem(title: title, submenu: profiles),
            TestMenuItem(title: "New Private Window", key: "N", modifiers: ApplicationMenuCommandPolicy.menuShiftModifier),
            TestMenuItem(title: "Share", submenu: [TestMenuItem(title: "Mail")])
        ]
    }
    let personal = TestMenuItem(title: "New Personal Window", key: "N")
    let work = TestMenuItem(title: "New Work Window")
    try expect(
        newWindowItem(safari("New Window", [work, personal])) == "New Personal Window",
        "with several profiles, the window should have the one that Command+N uses"
    )
    try expect(
        newWindowItem(safari("New Window", [work, TestMenuItem(title: "New School Window")])) == "New Work Window",
        "without a shortcut, the first profile will do"
    )
    try expect(
        newWindowItem(safari("Nowe okno", [work, personal])) == "New Personal Window",
        "the submenu should be found in every language"
    )
    try expect(
        newWindowItem(safari("New Window", [])) == nil,
        "an item with an empty submenu does nothing, so the shortcut has to be pressed instead"
    )
    try expect(newWindowItem([personal, work]) == "New Personal Window", "the profiles can also be in the menu itself")
}
