import AppKit
import Foundation

struct CollectionWindowSwitcherPlan {
    var action: CollectionWindowAction
    var appID: String
    var appName: String
    var launchURL: URL?
    var configuration: DesktopConfiguration
    var application: NSRunningApplication?
    var payloadURLs: [URL] = []
    var urlDeliveryMode: CollectionWindowURLDeliveryMode = .applicationOpenEvent
}

struct CollectionVisibleWindowFocusResult {
    var hasVisibleWindow: Bool?
    var didFocus: Bool
}

final class CollectionWindowController {
    private unowned let app: AppCoordinator
    private let inputSender = ApplicationInputSender()
    private let windowFocusService = ApplicationWindowFocusService()
    private lazy var urlDeliveryService = CollectionWindowURLDeliveryService(
        inputSender: inputSender,
        activationService: app.switcherCoordinator.activationService
    )
    private let pollInterval: TimeInterval = 0.04

    init(app: AppCoordinator) {
        self.app = app
    }

    func switcherPlan(
        for item: SwitcherItem,
        application: NSRunningApplication?,
        configuration: DesktopConfiguration
    ) -> CollectionWindowSwitcherPlan? {
        guard usesWindowPerCollectionBehavior(item) else {
            return nil
        }

        let presence = application.map {
            windowPresence(for: $0, in: configuration)
        } ?? .absent
        let hasVisibleWindow = application.map {
            app.switcherCoordinator.activationService.applicationHasVisibleNormalWindow($0)
        } ?? false
        let action = CollectionWindowPolicy.action(
            isEnabled: true,
            hasRunningApplication: application != nil,
            windowPresence: presence,
            hasVisibleWindow: hasVisibleWindow,
            context: .appSwitcher
        )
        desktopCollectionsDebugLog(
            "planned collection app window name=\(item.name) collection=\(configuration.name) action=\(action) presence=\(presence) visible=\(hasVisibleWindow)",
            category: "CollectionWindows"
        )
        return CollectionWindowSwitcherPlan(
            action: action,
            appID: item.id,
            appName: item.name,
            launchURL: item.launchURL,
            configuration: configuration,
            application: application
        )
    }

    func usesWindowPerCollectionBehavior(_ item: SwitcherItem) -> Bool {
        usesWindowPerCollectionBehavior(id: item.id, launchURL: item.launchURL)
    }

    func usesWindowPerCollectionBehavior(id: String, launchURL: URL?) -> Bool {
        let configuredEntries = app.settings.switcherWindowPerCollectionApps ?? []
        if configuredEntries.contains(where: { $0.id == id }) {
            return true
        }
        guard let launchPath = launchURL?.standardizedFileURL.path else {
            return false
        }
        return configuredEntries.contains { entry in
            app.switcherCoordinator.appIdentityLookupController.switcherLaunchURL(for: entry)?
                .standardizedFileURL.path == launchPath
        }
    }

    func performSwitcherPlan(
        _ plan: CollectionWindowSwitcherPlan,
        completion: @escaping (Bool) -> Void
    ) {
        let timeout = max(1.2, app.spacesAPI.missionControlWaitTime * 4)
        waitForConfiguration(
            plan.configuration,
            deadline: Date().addingTimeInterval(timeout)
        ) { [weak self] in
            guard let self else {
                completion(false)
                return
            }
            self.perform(plan, completion: completion)
        }
    }

    func windowPresence(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration
    ) -> SwitcherCollectionWindowPresence {
        app.switcherCoordinator.placementController.switcherWindowPresence(
            for: application,
            in: configuration
        )
    }

    func focusExistingWindow(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration
    ) -> Bool {
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let windowIDs = app.switcherCoordinator.placementService.knownWindowIDs(
            for: application,
            in: configuration,
            context: context
        )
        let focused = focusWindow(for: application, matching: windowIDs)
        if focused {
            desktopCollectionsDebugLog(
                "focused collection app window collection=\(configuration.name) pid=\(application.processIdentifier) windows=\(windowIDs.sorted())",
                category: "CollectionWindows"
            )
        }
        return focused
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

        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let existingWindowIDs = app.switcherCoordinator.placementService.knownWindowIDs(
            for: application,
            context: context
        )
        guard inputSender.postNewWindowShortcut(for: application, appName: appName) else {
            return false
        }

        let timeout = max(1.2, app.spacesAPI.missionControlWaitTime * 4)
        waitForNewWindow(
            for: application,
            appName: appName,
            configuration: configuration,
            excluding: existingWindowIDs,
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

    private func perform(
        _ plan: CollectionWindowSwitcherPlan,
        completion: @escaping (Bool) -> Void
    ) {
        switch plan.action {
        case .standardApplication:
            completion(false)
        case .reuseWindow:
            guard let application = plan.application else {
                completion(false)
                return
            }
            reuseOrCreateWindow(
                for: application,
                plan: plan,
                completion: completion
            )
        case .createWindow:
            guard let application = plan.application else {
                completion(launch(plan))
                return
            }
            createWindowUnlessPresent(
                for: application,
                plan: plan,
                completion: completion
            )
        case .launchApplication:
            completion(launch(plan))
        }
    }

    private func reuseOrCreateWindow(
        for application: NSRunningApplication,
        plan: CollectionWindowSwitcherPlan,
        completion: @escaping (Bool) -> Void
    ) {
        if focusExistingWindow(for: application, in: plan.configuration) {
            completeAfterDelivering(plan, to: application, succeeded: true, completion: completion)
            return
        }

        let presence = windowPresence(for: application, in: plan.configuration)
        if presence == .present {
            completeAfterDelivering(
                plan,
                to: application,
                succeeded: application.activate(options: []),
                completion: completion
            )
            return
        }
        if presence == .absent {
            desktopCollectionsDebugLog(
                "collection app reuse became create name=\(plan.appName) collection=\(plan.configuration.name) presence=\(presence)",
                category: "CollectionWindows"
            )
            requestNewWindow(
                for: application,
                plan: plan,
                completion: completion
            )
            return
        }

        let visibleWindow = focusPreferredVisibleWindow(
            for: application,
            in: plan.configuration
        )
        if visibleWindow.didFocus {
            completeAfterDelivering(plan, to: application, succeeded: true, completion: completion)
            return
        }
        if visibleWindow.hasVisibleWindow == true {
            completeAfterDelivering(
                plan,
                to: application,
                succeeded: application.activate(options: []),
                completion: completion
            )
            return
        }

        desktopCollectionsDebugLog(
            "collection app reuse became create name=\(plan.appName) collection=\(plan.configuration.name) presence=\(presence)",
            category: "CollectionWindows"
        )
        requestNewWindow(
            for: application,
            plan: plan,
            completion: completion
        )
    }

    private func createWindowUnlessPresent(
        for application: NSRunningApplication,
        plan: CollectionWindowSwitcherPlan,
        completion: @escaping (Bool) -> Void
    ) {
        if focusExistingWindow(for: application, in: plan.configuration) {
            completeAfterDelivering(plan, to: application, succeeded: true, completion: completion)
            return
        }
        requestNewWindow(
            for: application,
            plan: plan,
            completion: completion
        )
    }

    private func requestNewWindow(
        for application: NSRunningApplication,
        plan: CollectionWindowSwitcherPlan,
        completion: @escaping (Bool) -> Void
    ) {
        let requested = openNewWindow(
            appName: plan.appName,
            application: application,
            configuration: plan.configuration,
            urls: plan.payloadURLs,
            deliveryMode: plan.urlDeliveryMode,
            completion: completion
        )
        if !requested {
            completion(false)
        }
    }

    private func launch(_ plan: CollectionWindowSwitcherPlan) -> Bool {
        guard let launchURL = plan.launchURL else {
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = app.switcherCoordinator
            .appIdentityLookupController.switcherIdentityQuery(forStoredID: plan.appID)
            .requiresExactApplicationInstance
        configuration.allowsRunningApplicationSubstitution = false
        let completion: (NSRunningApplication?, Error?) -> Void = { [weak self] _, error in
            guard let error else {
                return
            }
            DispatchQueue.main.async {
                self?.app.setStatus(
                    "Could not launch \(plan.appName): \(error.localizedDescription)",
                    isError: true
                )
            }
        }
        if plan.payloadURLs.isEmpty {
            NSWorkspace.shared.openApplication(
                at: launchURL,
                configuration: configuration,
                completionHandler: completion
            )
        } else {
            NSWorkspace.shared.open(
                plan.payloadURLs,
                withApplicationAt: launchURL,
                configuration: configuration,
                completionHandler: completion
            )
        }
        return true
    }

    private func waitForConfiguration(
        _ configuration: DesktopConfiguration,
        deadline: Date,
        completion: @escaping () -> Void
    ) {
        if isConfigurationActive(configuration) || Date() >= deadline {
            completion()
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
        let targetWindowIDs = app.switcherCoordinator.placementService.knownWindowIDs(
            for: application,
            in: configuration,
            context: context
        )
        let newWindowIDs = targetWindowIDs.subtracting(existingWindowIDs)
        if !newWindowIDs.isEmpty {
            let focused = focusWindow(for: application, matching: newWindowIDs)
            if focused {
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
        }

        guard Date() < deadline, !application.isTerminated else {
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

    private func focusWindow(
        for application: NSRunningApplication,
        matching windowIDs: Set<WindowID>
    ) -> Bool {
        windowFocusService.focusWindow(
            processID: application.processIdentifier,
            matching: windowIDs
        )
    }

    private func completeAfterDelivering(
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
