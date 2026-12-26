import AppKit
import Foundation

enum CollectionWindowCreationResult: Equatable {
    case createdAndDelivered(windowIDs: Set<WindowID>)
    case reusedExistingAndDelivered(windowIDs: Set<WindowID>)
    case processTerminated
    case commandUnavailable
    case windowDidNotAppear
    case deliveryFailed(LinkDeliveryResult)

    var deliveryResult: LinkDeliveryResult {
        switch self {
        case .createdAndDelivered, .reusedExistingAndDelivered:
            return .delivered
        case .processTerminated:
            return .processTerminated
        case .commandUnavailable, .windowDidNotAppear:
            return .failed("It did not open a new window.")
        case let .deliveryFailed(result):
            return result
        }
    }
}

extension CollectionWindowController {
    func openNewWindow(
        appName: String,
        application: NSRunningApplication,
        configuration: DesktopConfiguration,
        urls: [URL],
        matchScope: CollectionNewWindowMatchScope = .collectionOrVisible,
        isObsolete: @escaping () -> Bool = { false },
        completion: @escaping (CollectionWindowCreationResult) -> Void
    ) {
        guard !application.isTerminated else {
            completion(.processTerminated)
            return
        }

        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }

        let placementService = app.switcherCoordinator.placementService
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let knownWindows = placementService.refreshedKnownWindows(
            for: application,
            context: context
        )
        let visibleBaseline = app.switcherCoordinator.activationService
            .visibleNormalWindowIDs(application) ?? []
        let baselineWindowIDs = knownWindows.ids.union(visibleBaseline)

        let targetSpaceIDs = placementService.targetSpaceIDs(
            for: configuration,
            context: context
        )
        let existingTargetWindowIDs = targetSpaceIDs.isEmpty
            ? Set<WindowID>()
            : SwitcherFreshWindowInventory.windowIDs(
                in: knownWindows,
                intersecting: targetSpaceIDs
            )
        if !existingTargetWindowIDs.isEmpty {
            urlDeliveryService.deliver(
                urls,
                to: application,
                appName: appName,
                targetWindowIDs: existingTargetWindowIDs
            ) { result in
                completion(
                    result.succeeded
                        ? .reusedExistingAndDelivered(windowIDs: existingTargetWindowIDs)
                        : (result == .processTerminated ? .processTerminated : .deliveryFailed(result))
                )
            }
            return
        }

        app.invalidateSwitcherPlacementStatusCache()
        guard let primaryMethod = windowCommandService.triggerNewWindow(
            for: application,
            appName: appName
        ) else {
            desktopCollectionsDebugLog(
                "could not trigger new-window command name=\(appName) pid=\(application.processIdentifier)",
                category: "CollectionWindows"
            )
            completion(.commandUnavailable)
            return
        }

        let startTime = Date()
        let baseTimeout: TimeInterval = urls.isEmpty ? 3.2 : 4.5
        let timeout = max(baseTimeout, app.spacesAPI.missionControlWaitTime * 8)
        let deadline = startTime.addingTimeInterval(timeout)

        desktopCollectionsDebugLog(
            "requested targeted app window name=\(appName) pid=\(application.processIdentifier) method=\(primaryMethod.rawValue) urls=\(urls.count) scope=\(matchScope)",
            category: "CollectionWindows"
        )
        waitForNewWindow(
            for: application,
            appName: appName,
            configuration: configuration,
            excluding: baselineWindowIDs,
            urls: urls,
            matchScope: matchScope,
            primaryMethod: primaryMethod,
            hasEscalated: false,
            startTime: startTime,
            deadline: deadline,
            isObsolete: isObsolete,
            completion: completion
        )
    }

    func waitForConfiguration(
        _ configuration: DesktopConfiguration,
        allowingFullscreenSpaces allowedFullscreenSpaceIDs: Set<SpaceID> = [],
        targetFullscreenSpaceIDByDisplayID: [String: SpaceID] = [:],
        deadline: Date,
        completion: @escaping (Bool) -> Void
    ) {
        if isConfigurationActive(
            configuration,
            allowingFullscreenSpaces: allowedFullscreenSpaceIDs,
            targetFullscreenSpaceIDByDisplayID: targetFullscreenSpaceIDByDisplayID
        ) {
            completion(true)
            return
        }
        if Date() >= deadline {
            completion(false)
            return
        }

        let startTime = Date()
        var finished = false
        var spaceObserver: NSObjectProtocol?
        var pollWorkItem: DispatchWorkItem?

        func finish(_ reached: Bool) {
            guard !finished else {
                return
            }
            finished = true
            if let spaceObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            }
            pollWorkItem?.cancel()
            completion(reached)
        }

        func evaluate() {
            if isConfigurationActive(
                configuration,
                allowingFullscreenSpaces: allowedFullscreenSpaceIDs,
                targetFullscreenSpaceIDByDisplayID: targetFullscreenSpaceIDByDisplayID
            ) {
                finish(true)
            } else if Date() >= deadline {
                finish(false)
            }
        }

        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            evaluate()
        }

        func schedulePoll() {
            guard !finished else {
                return
            }
            let elapsed = Date().timeIntervalSince(startTime)
            let interval = LinkDeliveryPipelinePolicy.pollInterval(elapsed: elapsed)
            let work = DispatchWorkItem {
                evaluate()
                schedulePoll()
            }
            pollWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: work)
        }

        schedulePoll()
    }

    private func isConfigurationActive(
        _ configuration: DesktopConfiguration,
        allowingFullscreenSpaces allowedFullscreenSpaceIDs: Set<SpaceID>,
        targetFullscreenSpaceIDByDisplayID: [String: SpaceID]
    ) -> Bool {
        guard let activeSpaces = try? app.spacesAPI.activeSpaces() else {
            return false
        }
        return CollectionWindowPolicy.isConfigurationActive(
            displays: app.displays,
            configuration: configuration,
            activeSpaces: activeSpaces,
            managedDisplayIDByDisplayID: app.managedDisplayIDByDisplayID,
            desktopSpaceIDByDisplayID: app.desktopSpaceIDByDisplayID,
            allowedFullscreenSpaceIDs: allowedFullscreenSpaceIDs,
            targetFullscreenSpaceIDByDisplayID: targetFullscreenSpaceIDByDisplayID,
            originUserSpaceForFullscreenSpace: { spaceID in
                self.app.spaceService.fullscreenSpaceStore.originUserSpace(forFullscreenSpaceID: spaceID)
            }
        )
    }

    private func waitForNewWindow(
        for application: NSRunningApplication,
        appName: String,
        configuration: DesktopConfiguration,
        excluding existingWindowIDs: Set<WindowID>,
        urls: [URL],
        matchScope: CollectionNewWindowMatchScope,
        primaryMethod: NewWindowCommandMethod,
        hasEscalated: Bool,
        startTime: Date,
        deadline: Date,
        isObsolete: @escaping () -> Bool,
        completion: @escaping (CollectionWindowCreationResult) -> Void
    ) {
        guard !isObsolete() else {
            app.invalidateSwitcherPlacementStatusCache()
            return
        }
        guard !application.isTerminated else {
            app.invalidateSwitcherPlacementStatusCache()
            completion(.processTerminated)
            return
        }

        let elapsed = Date().timeIntervalSince(startTime)
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let placementService = app.switcherCoordinator.placementService
        let knownWindows = placementService.refreshedKnownWindows(
            for: application,
            context: context
        )
        let targetSpaces = placementService.targetSpaceIDs(
            for: configuration,
            context: context
        )
        let collectionWindowIDs = targetSpaces.isEmpty
            ? Set<WindowID>()
            : SwitcherFreshWindowInventory.windowIDs(in: knownWindows, intersecting: targetSpaces)
        let visibleWindowIDs = app.switcherCoordinator.activationService
            .visibleNormalWindowIDs(application) ?? []

        let newWindowIDs = LinkDeliveryPipelinePolicy.selectNewWindowIDs(
            existingWindowIDs: existingWindowIDs,
            collectionWindowIDs: collectionWindowIDs,
            visibleWindowIDs: visibleWindowIDs,
            allWindowIDs: knownWindows.ids,
            matchScope: matchScope,
            elapsed: elapsed
        )

        if !newWindowIDs.isEmpty {
            app.invalidateSwitcherPlacementStatusCache()
            urlDeliveryService.deliver(
                urls,
                to: application,
                appName: appName,
                targetWindowIDs: newWindowIDs,
                closeInitialBlankTabAfterDelivery: !urls.isEmpty
            ) { result in
                let totalMs = Int(Date().timeIntervalSince(startTime) * 1000)
                desktopCollectionsDebugLog(
                    "created collection app window name=\(appName) collection=\(configuration.name) windows=\(newWindowIDs.sorted()) delivered=\(result.succeeded) elapsedMs=\(totalMs)",
                    category: "CollectionWindows"
                )
                if result.succeeded {
                    completion(.createdAndDelivered(windowIDs: newWindowIDs))
                } else if result == .processTerminated {
                    completion(.processTerminated)
                } else {
                    completion(.deliveryFailed(result))
                }
            }
            return
        }

        var nextEscalated = hasEscalated
        if LinkDeliveryPipelinePolicy.shouldEscalateNewWindowCommand(
            primaryMethod: primaryMethod,
            hasEscalated: hasEscalated,
            elapsed: elapsed
        ) {
            nextEscalated = true
            let escalated = windowCommandService.triggerNewWindow(
                for: application,
                appName: appName,
                using: .privateShortcut
            )
            desktopCollectionsDebugLog(
                "escalated new-window trigger to private shortcut name=\(appName) pid=\(application.processIdentifier) sent=\(escalated)",
                category: "CollectionWindows"
            )
        }

        guard Date() < deadline else {
            app.invalidateSwitcherPlacementStatusCache()
            let totalMs = Int(Date().timeIntervalSince(startTime) * 1000)
            desktopCollectionsDebugLog(
                "targeted app window did not appear name=\(appName) collection=\(configuration.name) elapsedMs=\(totalMs)",
                category: "CollectionWindows"
            )
            completion(.windowDidNotAppear)
            return
        }

        let interval = LinkDeliveryPipelinePolicy.pollInterval(elapsed: elapsed)
        DispatchQueue.main.asyncAfter(deadline: .now() + interval) { [weak self, application] in
            self?.waitForNewWindow(
                for: application,
                appName: appName,
                configuration: configuration,
                excluding: existingWindowIDs,
                urls: urls,
                matchScope: matchScope,
                primaryMethod: primaryMethod,
                hasEscalated: nextEscalated,
                startTime: startTime,
                deadline: deadline,
                isObsolete: isObsolete,
                completion: completion
            )
        }
    }

    func focusExistingWindowIDs(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration
    ) -> Set<WindowID> {
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let knownWindows = app.switcherCoordinator.placementService.knownWindows(
            for: application,
            context: context
        )
        let targetSpaces = app.switcherCoordinator.placementService.targetSpaceIDs(
            for: configuration,
            context: context
        )
        let windowIDs = targetSpaces.isEmpty
            ? Set<WindowID>()
            : SwitcherFreshWindowInventory.windowIDs(in: knownWindows, intersecting: targetSpaces)
        let focused = focusWindow(for: application, matching: windowIDs)
        if focused {
            let includesFullscreenWindow = windowIDs.contains { windowID in
                knownWindows.fullscreenSpaceIDsByWindowID[windowID]?.isEmpty == false
            }
            if includesFullscreenWindow {
                _ = application.activate(options: [])
            }
            desktopCollectionsDebugLog(
                "focused collection app window collection=\(configuration.name) pid=\(application.processIdentifier) windows=\(windowIDs.sorted()) fullscreen=\(includesFullscreenWindow)",
                category: "CollectionWindows"
            )
            return windowIDs
        }
        return []
    }

    func focusPreferredVisibleWindow(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration
    ) -> CollectionVisibleWindowFocusResult {
        guard let visibleWindowIDs = app.switcherCoordinator.activationService
            .visibleNormalWindowIDs(application) else {
            return CollectionVisibleWindowFocusResult(hasVisibleWindow: nil, didFocus: false)
        }
        guard !visibleWindowIDs.isEmpty else {
            return CollectionVisibleWindowFocusResult(hasVisibleWindow: false, didFocus: false)
        }

        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let collectionWindowIDs = app.switcherCoordinator.placementService.knownWindowIDs(
            for: application,
            in: configuration,
            context: context
        )
        let preferredWindowIDs = CollectionWindowPolicy.preferredVisibleWindowIDs(
            visibleWindowIDs: visibleWindowIDs,
            collectionWindowIDs: collectionWindowIDs
        )
        let focused = focusWindow(for: application, matching: preferredWindowIDs)
        desktopCollectionsDebugLog(
            "visible collection window selection collection=\(configuration.name) pid=\(application.processIdentifier) visible=\(visibleWindowIDs.sorted()) collectionMatches=\(collectionWindowIDs.sorted()) preferred=\(preferredWindowIDs.sorted()) focused=\(focused)",
            category: "CollectionWindows"
        )
        return CollectionVisibleWindowFocusResult(hasVisibleWindow: true, didFocus: focused)
    }

    func focusWindow(
        for application: NSRunningApplication,
        matching windowIDs: Set<WindowID>
    ) -> Bool {
        windowFocusService.focusWindow(
            processID: application.processIdentifier,
            matching: windowIDs
        )
    }

    func completeAfterDelivering(
        _ plan: CollectionWindowSwitcherPlan,
        to application: NSRunningApplication,
        targetWindowIDs: Set<WindowID>?,
        succeeded: Bool,
        completion: @escaping (LinkDeliveryResult) -> Void
    ) {
        guard !plan.payloadURLs.isEmpty else {
            completion(succeeded ? .delivered : .failed("It could not be shown."))
            return
        }
        urlDeliveryService.deliver(
            plan.payloadURLs,
            to: application,
            appName: plan.appName,
            targetWindowIDs: targetWindowIDs,
            completion: completion
        )
    }
}
