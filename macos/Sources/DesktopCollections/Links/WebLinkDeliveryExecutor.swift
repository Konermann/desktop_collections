import AppKit
import Foundation

final class WebLinkDeliveryExecutor {
    private struct DeliveryRequest {
        var url: URL
        var browser: LinkBrowserResolution
        var configuration: DesktopConfiguration
        var allowFallback = true
        var startTime = Date()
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
        _ url: URL,
        with browser: LinkBrowserResolution,
        configuration: DesktopConfiguration,
        completion: @escaping () -> Void
    ) {
        execute(DeliveryRequest(url: url, browser: browser, configuration: configuration, completion: completion))
    }

    private func execute(_ request: DeliveryRequest) {
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }

        let runningApplication = app.routedApplicationResolver.runningApplication(for: request.browser.application)
        let usesCollectionWindows = app.collectionWindowController.usesWindowPerCollectionBehavior(
            id: request.browser.reference.id,
            launchURL: request.browser.launchURL
        )
        let step = LinkDeliveryPipelinePolicy.plan(
            processState: captureProcessState(
                runningApplication: runningApplication,
                configuration: request.configuration,
                usesCollectionWindows: usesCollectionWindows
            ),
            usesCollectionWindows: usesCollectionWindows,
            showsOtherCollection: app.linkCollectionResolver.showsOtherCollection(than: request.configuration)
        )
        desktopCollectionsDebugLog(
            "planned web link step browser=\(request.browser.reference.name) collection=\(request.configuration.name) usesCollectionWindows=\(usesCollectionWindows) step=\(step)",
            category: "Links"
        )

        guard step != .switchToCollectionThenDeliver else {
            switchToCollectionAndDeliver(request)
            return
        }
        guard let runningApplication else {
            launch(request)
            return
        }
        switch step {
        case .launch, .switchToCollectionThenDeliver:
            launch(request)
        case .deliver:
            deliver(request, to: runningApplication)
        case let .focusWindowThenDeliver(targetWindowIDs):
            deliver(request, to: runningApplication, targetWindowIDs: targetWindowIDs)
        case .createCollectionWindowThenDeliver:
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
        let otherSpaces = app.settings.configurations.reduce(into: Set<SpaceID>()) { spaces, other in
            spaces.formUnion(placementService.targetSpaceIDs(for: other, context: context))
        }.subtracting(targetSpaces)
        let otherCollectionWindowIDs = SwitcherFreshWindowInventory
            .windowIDs(in: knownWindows, intersecting: otherSpaces)
            .subtracting(collectionWindowIDs)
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
                otherCollectionWindowIDs: otherCollectionWindowIDs,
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
            configuration: request.configuration,
            urls: [request.url],
            matchScope: .collectionOrVisible
        ) { [weak self, application] result in
            guard let self else {
                request.completion()
                return
            }
            switch result {
            case .commandUnavailable, .windowDidNotAppear:
                desktopCollectionsDebugLog(
                    "collection window creation fell back to direct URL delivery browser=\(request.browser.reference.name) reason=\(result)",
                    category: "Links"
                )
                self.deliver(request, to: application)
            case .createdAndDelivered, .reusedExistingAndDelivered, .processTerminated, .deliveryFailed:
                self.finish(request, result: result.deliveryResult, application: application)
            }
        }
    }

    private func deliver(
        _ request: DeliveryRequest,
        to application: NSRunningApplication,
        targetWindowIDs: Set<WindowID>? = nil
    ) {
        app.collectionWindowController.urlDeliveryService.deliver(
            [request.url],
            to: application,
            appName: request.browser.reference.name,
            targetWindowIDs: targetWindowIDs
        ) { [weak self, application] result in
            guard let self else {
                request.completion()
                return
            }
            self.finish(request, result: result, application: application)
        }
    }

    /// The way of editor links, which always lead to their collection.
    private func switchToCollectionAndDeliver(_ request: DeliveryRequest) {
        app.applicationLinkDeliveryService.deliver(
            [request.url],
            to: request.browser.application,
            in: request.configuration
        ) { [weak self] result in
            guard let self, !result.succeeded else {
                request.completion()
                return
            }
            self.handleDeliveryFailure(request, reason: result.problem)
        }
    }

    private func launch(_ request: DeliveryRequest) {
        app.applicationLinkLauncher.launch(
            request.browser.application,
            opening: [request.url]
        ) { [weak self] result, application in
            guard let self else {
                request.completion()
                return
            }
            guard result.succeeded else {
                self.handleDeliveryFailure(request, reason: result.problem)
                return
            }
            if let application {
                self.app.switcherCoordinator.activationController.markApplicationUsed(application)
            }
            request.completion()
        }
    }

    private func finish(
        _ request: DeliveryRequest,
        result: LinkDeliveryResult,
        application: NSRunningApplication
    ) {
        switch result {
        case .delivered:
            app.switcherCoordinator.activationController.markApplicationUsed(application)
            desktopCollectionsDebugLog(
                "delivered web link to running browser name=\(request.browser.reference.name) pid=\(application.processIdentifier) elapsedMs=\(request.elapsedMs)",
                category: "Links"
            )
            request.completion()
        case .processTerminated:
            launch(request)
        case .timedOut, .failed:
            handleDeliveryFailure(request, reason: result.problem)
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
        app.linkAlertController.report(request.url, "\(request.browser.reference.name) did not open it. \(reason)")
        request.completion()
    }
}
