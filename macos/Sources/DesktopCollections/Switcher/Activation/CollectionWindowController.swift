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
    var allowWorkspaceFallback: Bool = true
    var targetFullscreenSpaceIDs: Set<SpaceID> = []
    var targetFullscreenSpaceIDByDisplayID: [String: SpaceID] = [:]
    var targetFullscreenWindowIDs: Set<WindowID> = []
    var canActivateFullscreenNatively: Bool = false
    /// Becomes true once the user has picked something else. The plan then stops without taking the
    /// focus and without calling its completion. Links are always delivered.
    var isObsolete: () -> Bool = { false }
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
    lazy var windowCommandService = ApplicationWindowCommandService(inputSender: inputSender)
    let windowFocusService = ApplicationWindowFocusService()
    let fullscreenSpaceQueue = DispatchQueue(
        label: "io.github.konermann.desktopcollections.fullscreen-space-switch",
        qos: .userInitiated
    )
    lazy var urlDeliveryService = CollectionWindowURLDeliveryService(
        windowFocusService: windowFocusService,
        appleEventURLDelivery: app.appleEventURLDeliveryService
    )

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
        let fullscreenPlan: CollectionFullscreenTargetPlan
        let canActivateFullscreenNatively: Bool
        if action == .reuseWindow, let application {
            (fullscreenPlan, canActivateFullscreenNatively) = fullscreenDetails(
                for: application,
                in: configuration
            )
        } else {
            fullscreenPlan = .empty
            canActivateFullscreenNatively = false
        }
        desktopCollectionsDebugLog(
            "planned collection app window name=\(item.name) collection=\(configuration.name) action=\(action) presence=\(presence) visible=\(hasVisibleWindow) fullscreenSpaces=\(fullscreenPlan.allFullscreenSpaceIDs.sorted()) targetFullscreen=\(fullscreenPlan.fullscreenSpaceIDByDisplayID.values.sorted()) nativeFS=\(canActivateFullscreenNatively)",
            category: "CollectionWindows"
        )
        return CollectionWindowSwitcherPlan(
            action: action,
            appID: item.id,
            appName: item.name,
            launchURL: item.launchURL,
            configuration: configuration,
            application: application,
            targetFullscreenSpaceIDs: fullscreenPlan.allFullscreenSpaceIDs,
            targetFullscreenSpaceIDByDisplayID: fullscreenPlan.fullscreenSpaceIDByDisplayID,
            targetFullscreenWindowIDs: fullscreenPlan.fullscreenWindowIDs,
            canActivateFullscreenNatively: canActivateFullscreenNatively
        )
    }

    private var cachedWindowPerCollectionEntries: [SwitcherKnownApp]?
    private var cachedWindowPerCollectionIDs: Set<String> = []
    private var cachedWindowPerCollectionLaunchPaths: Set<String> = []

    func usesWindowPerCollectionBehavior(_ item: SwitcherItem) -> Bool {
        usesWindowPerCollectionBehavior(id: item.id, launchURL: item.launchURL)
    }

    func usesWindowPerCollectionBehavior(id: String, launchURL: URL?) -> Bool {
        let configuredEntries = app.settings.switcherWindowPerCollectionApps ?? []
        guard !configuredEntries.isEmpty else {
            return false
        }
        if cachedWindowPerCollectionEntries != configuredEntries {
            cachedWindowPerCollectionEntries = configuredEntries
            cachedWindowPerCollectionIDs = Set(configuredEntries.map(\.id))
            var launchPaths: Set<String> = []
            for entry in configuredEntries {
                if let url = app.switcherCoordinator.appIdentityLookupController.switcherLaunchURL(for: entry),
                   let path = app.switcherCoordinator.appIdentityLookupController.normalizedPath(url) {
                    launchPaths.insert(path)
                }
            }
            cachedWindowPerCollectionLaunchPaths = launchPaths
        }

        if cachedWindowPerCollectionIDs.contains(id) {
            return true
        }
        guard !cachedWindowPerCollectionLaunchPaths.isEmpty,
              let launchPath = app.switcherCoordinator.appIdentityLookupController.normalizedPath(launchURL) else {
            return false
        }
        return cachedWindowPerCollectionLaunchPaths.contains(launchPath)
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
        let targetsFullscreen = plan.action == .reuseWindow &&
            !plan.targetFullscreenSpaceIDByDisplayID.isEmpty
        let baseTimeout: TimeInterval = targetsFullscreen ? 2.2 : 1.2
        let timeout = max(baseTimeout, app.spacesAPI.missionControlWaitTime * (targetsFullscreen ? 6 : 4))
        let pendingFullscreenSpaces = targetsFullscreen
            ? unreachedFullscreenSpaceIDs(for: plan)
            : []
        let shouldEscalateNativeFullscreen = plan.canActivateFullscreenNatively && !pendingFullscreenSpaces.isEmpty
        if shouldEscalateNativeFullscreen {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
                guard let self, !plan.isObsolete() else {
                    return
                }
                let stillPending = self.unreachedFullscreenSpaceIDs(for: plan)
                if !stillPending.isEmpty {
                    self.gotoFullscreenSpaces(stillPending)
                }
            }
        }
        waitForConfiguration(
            plan.configuration,
            allowingFullscreenSpaces: plan.action == .reuseWindow ? plan.targetFullscreenSpaceIDs : [],
            targetFullscreenSpaceIDByDisplayID: targetsFullscreen ? plan.targetFullscreenSpaceIDByDisplayID : [:],
            deadline: Date().addingTimeInterval(timeout)
        ) { [weak self] reachedTarget in
            guard !plan.isObsolete() else {
                return
            }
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
        app.switcherCoordinator.placementSnapshotController.dropOutdatedWindows()
        return app.switcherCoordinator.placementController.switcherWindowPresence(
            for: application,
            in: configuration
        )
    }

    func applyConfiguration(for plan: CollectionWindowSwitcherPlan) {
        if app.settings.selectedConfigurationID != plan.configuration.id {
            try? app.settingsService.selectConfiguration(id: plan.configuration.id)
            app.saveSettings()
            app.collectionsController.refreshAll()
        }
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }
        let allowedFullscreenSpaces = plan.action == .reuseWindow ? plan.targetFullscreenSpaceIDs : []
        let targetFullscreenByDisplay = plan.action == .reuseWindow ? plan.targetFullscreenSpaceIDByDisplayID : [:]
        let activeSpaces = try? app.spacesAPI.activeSpaces()
        let displaysToSwitch = CollectionWindowPolicy.displaysToSwitch(
            displays: app.displays,
            configuration: plan.configuration,
            activeSpaces: activeSpaces,
            managedDisplayIDByDisplayID: app.managedDisplayIDByDisplayID,
            desktopSpaceIDByDisplayID: app.desktopSpaceIDByDisplayID,
            allowedFullscreenSpaceIDs: allowedFullscreenSpaces,
            targetFullscreenSpaceIDByDisplayID: targetFullscreenByDisplay,
            originUserSpaceForFullscreenSpace: { spaceID in
                self.app.spaceService.fullscreenSpaceStore.originUserSpace(forFullscreenSpaceID: spaceID)
            }
        )
        if !displaysToSwitch.isEmpty {
            do {
                try SpaceSwitcher.apply(configuration: plan.configuration, displays: displaysToSwitch)
            } catch {
                app.setStatus(error.localizedDescription, isError: true)
            }
        }
        if !targetFullscreenByDisplay.isEmpty {
            let pendingFullscreenSpaces = unreachedFullscreenSpaceIDs(
                for: plan,
                activeSpaces: activeSpaces
            )
            if !pendingFullscreenSpaces.isEmpty {
                if plan.canActivateFullscreenNatively, let application = plan.application {
                    if application.isHidden {
                        _ = application.unhide()
                    }
                    _ = application.activate(options: [])
                } else {
                    gotoFullscreenSpaces(pendingFullscreenSpaces)
                }
            }
        }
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
        if !plan.targetFullscreenWindowIDs.isEmpty,
           !plan.targetFullscreenSpaceIDByDisplayID.isEmpty {
            if application.isHidden {
                _ = application.unhide()
            }
            let focusedFS = focusWindow(for: application, matching: plan.targetFullscreenWindowIDs)
            let activatedFS = application.activate(options: [])
            if focusedFS || activatedFS {
                completeAfterDelivering(
                    plan,
                    to: application,
                    targetWindowIDs: plan.targetFullscreenWindowIDs,
                    succeeded: true,
                    completion: completion
                )
                return
            }
        }

        let focusedWindowIDs = focusExistingWindowIDs(for: application, in: plan.configuration)
        if !focusedWindowIDs.isEmpty {
            completeAfterDelivering(
                plan,
                to: application,
                targetWindowIDs: focusedWindowIDs,
                succeeded: true,
                completion: completion
            )
            return
        }

        let presence = windowPresence(for: application, in: plan.configuration)
        if presence == .present {
            completeAfterDelivering(
                plan,
                to: application,
                targetWindowIDs: nil,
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
            completeAfterDelivering(
                plan,
                to: application,
                targetWindowIDs: nil,
                succeeded: true,
                completion: completion
            )
            return
        }
        if visibleWindow.hasVisibleWindow == true {
            completeAfterDelivering(
                plan,
                to: application,
                targetWindowIDs: nil,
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
        let focusedWindowIDs = focusExistingWindowIDs(for: application, in: plan.configuration)
        if !focusedWindowIDs.isEmpty {
            completeAfterDelivering(
                plan,
                to: application,
                targetWindowIDs: focusedWindowIDs,
                succeeded: true,
                completion: completion
            )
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
        openNewWindow(
            appName: plan.appName,
            application: application,
            launchURL: plan.launchURL,
            configuration: plan.configuration,
            urls: plan.payloadURLs,
            matchScope: plan.payloadURLs.isEmpty ? .collectionOnly : .collectionOrVisible,
            allowWorkspaceFallback: plan.allowWorkspaceFallback,
            isObsolete: plan.isObsolete
        ) { [weak self] result in
            let hasNoWindow = result == .commandUnavailable || result == .windowDidNotAppear
            guard let self, hasNoWindow, !plan.payloadURLs.isEmpty else {
                completion(result.succeeded)
                return
            }
            // Better the link in an existing window than no link at all.
            self.completeAfterDelivering(
                plan,
                to: application,
                targetWindowIDs: nil,
                succeeded: false,
                completion: completion
            )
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
