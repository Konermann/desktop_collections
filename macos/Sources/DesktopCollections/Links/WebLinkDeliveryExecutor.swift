import AppKit
import Foundation

final class WebLinkDeliveryExecutor {
    private struct DeliveryRequest {
        var urls: [URL]
        var browser: LinkBrowserResolution
        var configuration: DesktopConfiguration
        var allowFallback: Bool
        var startTime: Date
        var completion: () -> Void

        var elapsedMs: Int {
            Int(Date().timeIntervalSince(startTime) * 1000)
        }
    }

    private unowned let app: AppCoordinator
    private let resolver: LinkBrowserResolver

    init(app: AppCoordinator, resolver: LinkBrowserResolver) {
        self.app = app
        self.resolver = resolver
    }

    func open(
        _ urls: [URL],
        with browser: LinkBrowserResolution,
        configuration: DesktopConfiguration,
        allowFallback: Bool,
        startTime: Date,
        completion: @escaping () -> Void
    ) {
        let request = DeliveryRequest(
            urls: urls,
            browser: browser,
            configuration: configuration,
            allowFallback: allowFallback,
            startTime: startTime,
            completion: completion
        )
        execute(request)
    }

    private func execute(_ request: DeliveryRequest) {
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }

        let runningApplication = resolver.runningApplication(for: request.browser)
        let usesCollectionWindows = app.collectionWindowController.usesWindowPerCollectionBehavior(
            id: request.browser.reference.id,
            launchURL: request.browser.launchURL
        )
        let processState = captureProcessState(
            runningApplication: runningApplication,
            configuration: request.configuration,
            usesCollectionWindows: usesCollectionWindows
        )
        let hasSibling = !request.browser.isParallShortcut &&
            runningApplication == nil &&
            resolver.hasSiblingProcessSharingBundleURL(for: request.browser)
        let requiresExact = app.switcherCoordinator.appIdentityLookupController
            .switcherIdentityQuery(forStoredID: request.browser.reference.id)
            .requiresExactApplicationInstance

        let step = LinkDeliveryPipelinePolicy.plan(
            processState: processState,
            usesCollectionWindows: usesCollectionWindows,
            isParallShortcut: request.browser.isParallShortcut,
            hasSiblingProcessSharingBundle: hasSibling,
            requiresExactInstance: requiresExact
        )

        desktopCollectionsDebugLog(
            "planned web link step browser=\(request.browser.reference.name) collection=\(request.configuration.name) usesCollectionWindows=\(usesCollectionWindows) step=\(step)",
            category: "Links"
        )

        switch step {
        case let .coldLaunch(strategy):
            launch(request, strategy: strategy)
        case .awaitLaunchThenDeliver:
            guard let runningApplication else {
                launchCold(request)
                return
            }
            deliverToRunningProcess(
                request,
                application: runningApplication,
                targetWindowIDs: nil,
                activateApplication: true,
                allowColdRelaunch: true
            )
        case let .deliverDirectToRunningProcess(activateApplication):
            guard let runningApplication else {
                launchCold(request)
                return
            }
            deliverToRunningProcess(
                request,
                application: runningApplication,
                targetWindowIDs: nil,
                activateApplication: activateApplication,
                allowColdRelaunch: true
            )
        case let .focusWindowThenDeliver(targetWindowIDs, activateApplication):
            guard let runningApplication else {
                launchCold(request)
                return
            }
            deliverToRunningProcess(
                request,
                application: runningApplication,
                targetWindowIDs: targetWindowIDs,
                activateApplication: activateApplication,
                allowColdRelaunch: true
            )
        case .createCollectionWindowThenDeliver:
            guard let runningApplication else {
                launchCold(request)
                return
            }
            createCollectionWindowAndDeliver(request, application: runningApplication)
        }
    }

    private func captureProcessState(
        runningApplication: NSRunningApplication?,
        configuration: DesktopConfiguration,
        usesCollectionWindows: Bool
    ) -> LinkProcessState {
        guard let runningApplication, !runningApplication.isTerminated else {
            return .notRunning
        }
        guard runningApplication.isFinishedLaunching else {
            return .launching
        }
        guard usesCollectionWindows else {
            return .running(
                LinkWindowSnapshot(
                    hasAnyNormalWindow: nil,
                    visibleWindowIDs: nil,
                    collectionWindowIDs: [],
                    windowPresence: .unknown
                )
            )
        }

        let visibleWindowIDs = app.switcherCoordinator.activationService
            .visibleNormalWindowIDs(runningApplication)
        let placementService = app.switcherCoordinator.placementService
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let knownWindows = placementService.refreshedKnownWindows(
            for: runningApplication,
            context: context
        )
        let targetSpaces = placementService.targetSpaceIDs(
            for: configuration,
            context: context
        )
        let collectionWindowIDs = targetSpaces.isEmpty
            ? Set<WindowID>()
            : SwitcherFreshWindowInventory.windowIDs(in: knownWindows, intersecting: targetSpaces)
        let reportedSpaces = knownWindows.ids.map { windowID in
            knownWindows.spaceIDsByWindowID[windowID].map(Array.init)
        }
        let rawPresence = SwitcherWindowPresenceResolver.presence(
            expectedSpaceIDs: targetSpaces,
            reportedWindowSpaceIDs: reportedSpaces
        )
        let presence: SwitcherCollectionWindowPresence =
            (rawPresence == .absent && !knownWindows.isComplete) ? .unknown : rawPresence
        let hasAnyNormalWindow: Bool? = knownWindows.isComplete ? !knownWindows.ids.isEmpty : nil

        return .running(
            LinkWindowSnapshot(
                hasAnyNormalWindow: hasAnyNormalWindow,
                visibleWindowIDs: visibleWindowIDs,
                collectionWindowIDs: collectionWindowIDs,
                windowPresence: presence
            )
        )
    }

    private func createCollectionWindowAndDeliver(
        _ request: DeliveryRequest,
        application: NSRunningApplication
    ) {
        app.collectionWindowController.openNewWindow(
            appName: request.browser.reference.name,
            application: application,
            launchURL: request.browser.launchURL,
            configuration: request.configuration,
            urls: request.urls,
            matchScope: .collectionOrVisible,
            allowWorkspaceFallback: !request.browser.isParallShortcut
        ) { [weak self, application] result in
            guard let self else {
                request.completion()
                return
            }
            switch result {
            case .createdAndDelivered, .reusedExistingAndDelivered:
                self.app.switcherCoordinator.activationController.markApplicationUsed(application)
                desktopCollectionsDebugLog(
                    "completed collection-window link delivery browser=\(request.browser.reference.name) elapsedMs=\(request.elapsedMs)",
                    category: "Links"
                )
                request.completion()
            case .processTerminated:
                self.launchCold(request)
            case .commandUnavailable, .windowDidNotAppear:
                desktopCollectionsDebugLog(
                    "collection window creation fell back to direct URL delivery browser=\(request.browser.reference.name) reason=\(result)",
                    category: "Links"
                )
                self.deliverToRunningProcess(
                    request,
                    application: application,
                    targetWindowIDs: nil,
                    activateApplication: true,
                    allowColdRelaunch: true
                )
            case let .deliveryFailed(deliveryResult):
                self.handleDeliveryFailure(request, reason: "\(deliveryResult)")
            }
        }
    }

    private func deliverToRunningProcess(
        _ request: DeliveryRequest,
        application: NSRunningApplication,
        targetWindowIDs: Set<WindowID>?,
        activateApplication: Bool,
        allowColdRelaunch: Bool
    ) {
        app.collectionWindowController.urlDeliveryService.deliver(
            request.urls,
            to: application,
            appName: request.browser.reference.name,
            launchURL: request.browser.launchURL,
            targetWindowIDs: targetWindowIDs,
            activateApplication: activateApplication,
            allowWorkspaceFallback: !request.browser.isParallShortcut
        ) { [weak self, application] result in
            guard let self else {
                request.completion()
                return
            }
            switch result {
            case .delivered:
                self.app.switcherCoordinator.activationController.markApplicationUsed(application)
                desktopCollectionsDebugLog(
                    "delivered web links to running browser name=\(request.browser.reference.name) pid=\(application.processIdentifier) elapsedMs=\(request.elapsedMs)",
                    category: "Links"
                )
                request.completion()
            case .processTerminated where allowColdRelaunch:
                self.launchCold(request)
            case .processTerminated, .timedOut, .failed:
                self.handleDeliveryFailure(request, reason: "\(result)")
            }
        }
    }

    private func launchCold(_ request: DeliveryRequest) {
        let hasSibling = !request.browser.isParallShortcut &&
            resolver.hasSiblingProcessSharingBundleURL(for: request.browser)
        let requiresExact = app.switcherCoordinator.appIdentityLookupController
            .switcherIdentityQuery(forStoredID: request.browser.reference.id)
            .requiresExactApplicationInstance
        let strategy = LinkDeliveryPipelinePolicy.coldLaunchStrategy(
            isParallShortcut: request.browser.isParallShortcut,
            hasSiblingProcessSharingBundle: hasSibling,
            requiresExactInstance: requiresExact
        )
        launch(request, strategy: strategy)
    }

    private func launch(
        _ request: DeliveryRequest,
        strategy: ColdLaunchURLStrategy
    ) {
        let openConfiguration = NSWorkspace.OpenConfiguration()
        openConfiguration.activates = true
        openConfiguration.allowsRunningApplicationSubstitution = false

        let handleCompletion: (NSRunningApplication?, Error?) -> Void = { [weak self] application, error in
            DispatchQueue.main.async {
                guard let self else {
                    request.completion()
                    return
                }
                if error == nil {
                    if let application, !application.isTerminated {
                        self.app.switcherCoordinator.activationController.markApplicationUsed(application)
                    }
                    desktopCollectionsDebugLog(
                        "cold-launched browser name=\(request.browser.reference.name) strategy=\(strategy) elapsedMs=\(request.elapsedMs)",
                        category: "Links"
                    )
                    if request.browser.isParallShortcut {
                        self.awaitParallSpawnedProcess(
                            for: request.browser,
                            deadline: Date().addingTimeInterval(1.8),
                            completion: request.completion
                        )
                    } else {
                        request.completion()
                    }
                    return
                }

                // If LaunchServices reported an error (e.g. slow launch timeout) while the browser
                // process IS now running, recover by delivering URLs directly to it.
                if let liveApp = self.resolver.runningApplication(for: request.browser) ??
                    application.flatMap({ $0.isTerminated ? nil : $0 }) {
                    desktopCollectionsDebugLog(
                        "launch returned error but browser is running; recovering via verified AppleEvent name=\(request.browser.reference.name) pid=\(liveApp.processIdentifier)",
                        category: "Links"
                    )
                    self.deliverToRunningProcess(
                        request,
                        application: liveApp,
                        targetWindowIDs: nil,
                        activateApplication: true,
                        allowColdRelaunch: false
                    )
                    return
                }

                self.handleDeliveryFailure(
                    request,
                    reason: error?.localizedDescription ?? "Unknown launch error"
                )
            }
        }

        switch strategy {
        case let .workspaceOpenURLs(createsNewInstance):
            openConfiguration.createsNewApplicationInstance = createsNewInstance
            NSWorkspace.shared.open(
                request.urls,
                withApplicationAt: request.browser.launchURL,
                configuration: openConfiguration,
                completionHandler: handleCompletion
            )
        case let .openApplicationWithArguments(createsNewInstance):
            openConfiguration.createsNewApplicationInstance = createsNewInstance
            openConfiguration.arguments = request.urls.map(\.absoluteString)
            NSWorkspace.shared.openApplication(
                at: request.browser.launchURL,
                configuration: openConfiguration,
                completionHandler: handleCompletion
            )
        }
    }

    private func awaitParallSpawnedProcess(
        for browser: LinkBrowserResolution,
        deadline: Date,
        completion: @escaping () -> Void
    ) {
        if resolver.runningApplication(for: browser) != nil || Date() >= deadline {
            completion()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else {
                completion()
                return
            }
            self.awaitParallSpawnedProcess(for: browser, deadline: deadline, completion: completion)
        }
    }

    private func handleDeliveryFailure(
        _ request: DeliveryRequest,
        reason: String
    ) {
        if request.allowFallback,
           let fallback = resolver.baselineBrowser(),
           fallback.key != request.browser.key {
            desktopCollectionsDebugLog(
                "browser route failed browser=\(request.browser.reference.name) reason=\(reason); trying fallback=\(fallback.reference.name)",
                category: "Links"
            )
            var fallbackRequest = request
            fallbackRequest.browser = fallback
            fallbackRequest.allowFallback = false
            execute(fallbackRequest)
            return
        }
        app.setStatus(
            "Could not open the link with \(request.browser.reference.name): \(reason)",
            isError: true
        )
        request.completion()
    }
}
