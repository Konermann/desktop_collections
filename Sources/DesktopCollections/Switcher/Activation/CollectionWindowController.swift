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

struct CollectionWindowSwitcherOutcome {
    var succeeded: Bool
    var reachedConfiguration: Bool
}

final class CollectionWindowController {
    unowned let app: AppCoordinator
    let inputSender = ApplicationInputSender()
    let windowFocusService = ApplicationWindowFocusService()
    lazy var urlDeliveryService = CollectionWindowURLDeliveryService(
        inputSender: inputSender,
        activationService: app.switcherCoordinator.activationService
    )
    let pollInterval: TimeInterval = 0.08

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
        performSwitcherPlanWithOutcome(plan) { outcome in
            completion(outcome.succeeded)
        }
    }

    func performSwitcherPlanWithOutcome(
        _ plan: CollectionWindowSwitcherPlan,
        completion: @escaping (CollectionWindowSwitcherOutcome) -> Void
    ) {
        let timeout = max(1.2, app.spacesAPI.missionControlWaitTime * 4)
        waitForConfiguration(
            plan.configuration,
            deadline: Date().addingTimeInterval(timeout)
        ) { [weak self] reachedTarget in
            guard let self else {
                completion(
                    CollectionWindowSwitcherOutcome(
                        succeeded: false,
                        reachedConfiguration: false
                    )
                )
                return
            }
            if !reachedTarget {
                desktopCollectionsDebugLog(
                    "collection did not become active name=\(plan.configuration.name)",
                    category: "CollectionWindows"
                )
                guard CollectionWindowPolicy.continuesAfterConfigurationTimeout(plan.action) else {
                    completion(
                        CollectionWindowSwitcherOutcome(
                            succeeded: false,
                            reachedConfiguration: false
                        )
                    )
                    return
                }
            }
            self.perform(plan) { succeeded in
                completion(
                    CollectionWindowSwitcherOutcome(
                        succeeded: succeeded,
                        reachedConfiguration: reachedTarget
                    )
                )
            }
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
        let launchTarget = SwitcherLaunchTargetPolicy.resolution(for: launchURL) {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }
        guard launchTarget.strategy == .applicationBundle else {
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
                at: launchTarget.launchURL,
                configuration: configuration,
                completionHandler: completion
            )
        } else {
            NSWorkspace.shared.open(
                plan.payloadURLs,
                withApplicationAt: launchTarget.launchURL,
                configuration: configuration,
                completionHandler: completion
            )
        }
        return true
    }

}
