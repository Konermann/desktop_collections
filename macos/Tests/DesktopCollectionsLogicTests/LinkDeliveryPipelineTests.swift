import Foundation

func testLinkDeliveryPlanColdLaunchStrategies() throws {
    let nativeNoSibling = LinkDeliveryPipelinePolicy.plan(
        processState: .notRunning,
        usesCollectionWindows: true,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: false,
        requiresExactInstance: false
    )
    try expect(
        nativeNoSibling == .coldLaunch(.workspaceOpenURLs(createsNewInstance: false)),
        "native cold launch without sibling processes should use LaunchServices openURLs without duplicating instances"
    )

    let nativeWithParallSibling = LinkDeliveryPipelinePolicy.plan(
        processState: .notRunning,
        usesCollectionWindows: true,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: true,
        requiresExactInstance: false
    )
    try expect(
        nativeWithParallSibling == .coldLaunch(.workspaceOpenURLs(createsNewInstance: true)),
        "native cold launch while a Parall sibling shares its bundle must request a new application instance"
    )

    let parallLaunch = LinkDeliveryPipelinePolicy.plan(
        processState: .notRunning,
        usesCollectionWindows: false,
        isParallShortcut: true,
        hasSiblingProcessSharingBundle: true,
        requiresExactInstance: true
    )
    try expect(
        parallLaunch == .coldLaunch(.openApplicationWithArguments(createsNewInstance: false)),
        "Parall shortcut cold launches should pass URLs via openApplication arguments"
    )
}

func testLinkDeliveryPlanLaunchingAndZeroWindowRunningProcesses() throws {
    let midLaunchCollectionBrowser = LinkDeliveryPipelinePolicy.plan(
        processState: .launching,
        usesCollectionWindows: true,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: false,
        requiresExactInstance: false
    )
    try expect(
        midLaunchCollectionBrowser == .awaitLaunchThenDeliver,
        "a mid-launch browser must wait for launch readiness instead of triggering Cmd+N"
    )

    let standardRunning = LinkDeliveryPipelinePolicy.plan(
        processState: .running(
            LinkWindowSnapshot(
                hasAnyNormalWindow: true,
                visibleWindowIDs: [],
                collectionWindowIDs: [],
                windowPresence: .absent
            )
        ),
        usesCollectionWindows: false,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: false,
        requiresExactInstance: false
    )
    try expect(
        standardRunning == .deliverDirectToRunningProcess(activateApplication: true),
        "a standard running browser should receive verified direct URL delivery"
    )

    let zeroWindowCollectionBrowser = LinkDeliveryPipelinePolicy.plan(
        processState: .running(
            LinkWindowSnapshot(
                hasAnyNormalWindow: false,
                visibleWindowIDs: [],
                collectionWindowIDs: [],
                windowPresence: .absent
            )
        ),
        usesCollectionWindows: true,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: false,
        requiresExactInstance: false
    )
    try expect(
        zeroWindowCollectionBrowser == .deliverDirectToRunningProcess(activateApplication: true),
        "a running collection browser with zero open windows anywhere should receive direct kAEGetURL so it opens a clean window at the URL"
    )
}

func testLinkDeliveryPlanCollectionWindowSelectionAndCreation() throws {
    let visibleMatchingCollection = LinkDeliveryPipelinePolicy.plan(
        processState: .running(
            LinkWindowSnapshot(
                hasAnyNormalWindow: true,
                visibleWindowIDs: [10, 20],
                collectionWindowIDs: [20, 30],
                windowPresence: .present
            )
        ),
        usesCollectionWindows: true,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: false,
        requiresExactInstance: false
    )
    try expect(
        visibleMatchingCollection == .focusWindowThenDeliver(targetWindowIDs: [20], activateApplication: true),
        "a visible window belonging to the selected collection should be focused before URL delivery"
    )

    let visibleOnMismatchedDesktop = LinkDeliveryPipelinePolicy.plan(
        processState: .running(
            LinkWindowSnapshot(
                hasAnyNormalWindow: true,
                visibleWindowIDs: [55],
                collectionWindowIDs: [10],
                windowPresence: .present
            )
        ),
        usesCollectionWindows: true,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: false,
        requiresExactInstance: false
    )
    try expect(
        visibleOnMismatchedDesktop == .focusWindowThenDeliver(targetWindowIDs: [55], activateApplication: true),
        "a visible browser window on the active Space should be reused before jumping Spaces or creating a window"
    )

    let hiddenCollectionWindow = LinkDeliveryPipelinePolicy.plan(
        processState: .running(
            LinkWindowSnapshot(
                hasAnyNormalWindow: true,
                visibleWindowIDs: [],
                collectionWindowIDs: [42],
                windowPresence: .present
            )
        ),
        usesCollectionWindows: true,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: false,
        requiresExactInstance: false
    )
    try expect(
        hiddenCollectionWindow == .focusWindowThenDeliver(targetWindowIDs: [42], activateApplication: true),
        "a collection window on another Space should be focused and verified before URL delivery"
    )

    let otherSpaceOnly = LinkDeliveryPipelinePolicy.plan(
        processState: .running(
            LinkWindowSnapshot(
                hasAnyNormalWindow: true,
                visibleWindowIDs: [],
                collectionWindowIDs: [],
                windowPresence: .absent
            )
        ),
        usesCollectionWindows: true,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: false,
        requiresExactInstance: false
    )
    try expect(
        otherSpaceOnly == .createCollectionWindowThenDeliver,
        "a running collection browser with windows only on other Spaces should create a new collection window"
    )

    let incompleteWindowDiscovery = LinkDeliveryPipelinePolicy.plan(
        processState: .running(
            LinkWindowSnapshot(
                hasAnyNormalWindow: nil,
                visibleWindowIDs: [],
                collectionWindowIDs: [],
                windowPresence: .unknown
            )
        ),
        usesCollectionWindows: true,
        isParallShortcut: false,
        hasSiblingProcessSharingBundle: false,
        requiresExactInstance: false
    )
    try expect(
        incompleteWindowDiscovery == .createCollectionWindowThenDeliver,
        "unknown non-visible window presence should still create a new window instead of stealing another Space's window"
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
    func transport(
        _ permission: AutomationPermission,
        canUseWorkspace: Bool = true,
        isOnlyCopy: Bool = true
    ) -> LinkTransport {
        LinkDeliveryPipelinePolicy.transport(
            permission: permission,
            canUseWorkspace: canUseWorkspace,
            isOnlyCopy: isOnlyCopy
        )
    }
    try expect(transport(.granted) == .appleEvent, "with the permission, the link goes to the exact process")
    try expect(transport(.undecided) == .workspace, "without an answer, macOS should not have to ask")
    try expect(transport(.denied) == .workspace, "a refused permission should not cost a link")
    try expect(
        transport(.undecided, isOnlyCopy: false) == .askForPermission,
        "with two copies of an app, only the permission leads to the right one"
    )
    try expect(transport(.denied, isOnlyCopy: false) == .workspace, "the wrong copy is better than a lost link")
    try expect(transport(.undecided, canUseWorkspace: false) == .askForPermission, "a Parall copy needs the permission")
    try expect(transport(.denied, canUseWorkspace: false) == .unavailable, "a Parall copy cannot be reached without it")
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
