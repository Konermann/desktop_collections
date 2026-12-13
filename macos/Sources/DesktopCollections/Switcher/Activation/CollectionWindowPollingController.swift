import AppKit
import Foundation

extension CollectionWindowController {
    @discardableResult
    func openNewWindow(
        appName: String,
        application: NSRunningApplication,
        configuration: DesktopConfiguration,
        urls: [URL],
        deliveryMode: CollectionWindowURLDeliveryMode = .browserCurrentTab,
        completion: @escaping (Bool) -> Void
    ) -> Bool {
        guard !application.isTerminated else {
            return false
        }

        let placementService = app.switcherCoordinator.placementService
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let knownWindows = placementService.refreshedKnownWindows(
            for: application,
            context: context
        )
        guard knownWindows.isComplete else {
            completion(false)
            return true
        }
        let targetWindowIDs = SwitcherFreshWindowInventory.windowIDs(
            in: knownWindows,
            intersecting: placementService.targetSpaceIDs(
                for: configuration,
                context: context
            )
        )
        if !targetWindowIDs.isEmpty {
            guard focusWindow(for: application, matching: targetWindowIDs) else {
                completion(false)
                return true
            }
            urlDeliveryService.deliver(
                urls,
                to: application,
                mode: deliveryMode,
                completion: completion
            )
            return true
        }

        app.invalidateSwitcherPlacementStatusCache()
        guard inputSender.postNewWindowShortcut(for: application, appName: appName) else {
            return false
        }

        let timeout = max(1.2, app.spacesAPI.missionControlWaitTime * 4)
        waitForNewWindow(
            for: application,
            appName: appName,
            configuration: configuration,
            excluding: knownWindows.ids,
            urls: urls,
            deliveryMode: deliveryMode,
            deadline: Date().addingTimeInterval(timeout),
            completion: completion
        )
        desktopCollectionsDebugLog(
            "requested targeted app window name=\(appName) pid=\(application.processIdentifier) urls=\(urls.count)",
            category: "CollectionWindows"
        )
        return true
    }

    func waitForConfiguration(
        _ configuration: DesktopConfiguration,
        deadline: Date,
        completion: @escaping (Bool) -> Void
    ) {
        if isConfigurationActive(configuration) {
            completion(true)
            return
        }
        if Date() >= deadline {
            completion(false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval) { [weak self] in
            self?.waitForConfiguration(configuration, deadline: deadline, completion: completion)
        }
    }

    private func isConfigurationActive(_ configuration: DesktopConfiguration) -> Bool {
        guard let activeSpaces = try? app.spacesAPI.activeSpaces() else {
            return false
        }
        return app.displays.allSatisfy { display in
            guard let desktopNumber = configuration.assignments[display.id],
                  let expectedSpaceID = app.desktopSpaceIDByDisplayID[display.id]?[desktopNumber],
                  let managedDisplayID = app.managedDisplayIDByDisplayID[display.id] else {
                return false
            }
            return activeSpaces[managedDisplayID] == expectedSpaceID
        }
    }

    private func waitForNewWindow(
        for application: NSRunningApplication,
        appName: String,
        configuration: DesktopConfiguration,
        excluding existingWindowIDs: Set<WindowID>,
        urls: [URL],
        deliveryMode: CollectionWindowURLDeliveryMode,
        deadline: Date,
        completion: @escaping (Bool) -> Void
    ) {
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let targetWindowIDs = app.switcherCoordinator.placementService.refreshedKnownWindowIDs(
            for: application,
            in: configuration,
            context: context
        )
        let newWindowIDs = targetWindowIDs.subtracting(existingWindowIDs)
        if !newWindowIDs.isEmpty,
           focusWindow(for: application, matching: newWindowIDs) {
            app.invalidateSwitcherPlacementStatusCache()
            urlDeliveryService.deliver(
                urls,
                to: application,
                mode: deliveryMode
            ) { delivered in
                desktopCollectionsDebugLog(
                    "created collection app window name=\(appName) collection=\(configuration.name) windows=\(newWindowIDs.sorted()) delivered=\(delivered)",
                    category: "CollectionWindows"
                )
                completion(delivered)
            }
            return
        }

        guard Date() < deadline, !application.isTerminated else {
            app.invalidateSwitcherPlacementStatusCache()
            desktopCollectionsDebugLog(
                "targeted app window did not appear name=\(appName) collection=\(configuration.name)",
                category: "CollectionWindows"
            )
            completion(false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval) { [weak self] in
            self?.waitForNewWindow(
                for: application,
                appName: appName,
                configuration: configuration,
                excluding: existingWindowIDs,
                urls: urls,
                deliveryMode: deliveryMode,
                deadline: deadline,
                completion: completion
            )
        }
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
        succeeded: Bool,
        completion: @escaping (Bool) -> Void
    ) {
        guard succeeded else {
            completion(false)
            return
        }
        urlDeliveryService.deliver(
            plan.payloadURLs,
            to: application,
            mode: plan.urlDeliveryMode,
            completion: completion
        )
    }
}
