import AppKit
import Foundation

final class ApplicationLinkDeliveryService {
    private unowned let app: AppCoordinator
    private let resolver: RoutedApplicationResolver

    init(app: AppCoordinator, resolver: RoutedApplicationResolver) {
        self.app = app
        self.resolver = resolver
    }

    func deliver(
        _ urls: [URL],
        to target: RoutedApplicationResolution,
        in configuration: DesktopConfiguration,
        completion: @escaping (Bool) -> Void
    ) {
        let runningApplication = resolver.runningApplication(for: target)
        let item = SwitcherItem(
            id: target.reference.id,
            name: target.reference.name,
            application: runningApplication,
            launchURL: target.launchURL,
            iconPath: target.launchURL.path
        )

        if app.collectionWindowController.usesWindowPerCollectionBehavior(item) {
            guard var plan = app.collectionWindowController.switcherPlan(
                for: item,
                application: runningApplication,
                configuration: configuration
            ) else {
                completion(false)
                return
            }
            app.collectionWindowController.applyConfiguration(for: plan)
            plan.payloadURLs = urls
            plan.allowWorkspaceFallback = !target.isParallShortcut
            app.collectionWindowController.performSwitcherPlan(plan, completion: completion)
            return
        }

        if let runningApplication {
            app.switcherCoordinator.transitionController.activateExistingApplication(
                runningApplication,
                item: item,
                configuration: configuration
            ) { [weak self, runningApplication] focused in
                guard let self else {
                    completion(false)
                    return
                }
                guard focused else {
                    completion(false)
                    return
                }
                guard !urls.isEmpty else {
                    self.app.switcherCoordinator.activationController.markSwitcherItemUsed(
                        item,
                        applicationOverride: runningApplication
                    )
                    completion(true)
                    return
                }
                self.app.appleEventURLDeliveryService.deliverURLs(
                    urls,
                    to: runningApplication,
                    appName: target.reference.name,
                    launchURL: target.launchURL,
                    allowWorkspaceFallback: !target.isParallShortcut
                ) { [weak self, runningApplication] result in
                    guard let self else {
                        completion(false)
                        return
                    }
                    if result == .processTerminated {
                        self.launch(urls, target: target, item: item, completion: completion)
                        return
                    }
                    if result.succeeded {
                        self.app.switcherCoordinator.activationController.markSwitcherItemUsed(
                            item,
                            applicationOverride: runningApplication
                        )
                    }
                    completion(result.succeeded)
                }
            }
            return
        }

        selectAndApply(configuration)
        guard !app.displays.isEmpty else {
            launch(urls, target: target, item: item, completion: completion)
            return
        }
        let timeout = max(1.0, app.spacesAPI.missionControlWaitTime * 3)
        app.collectionWindowController.waitForConfiguration(
            configuration,
            deadline: Date().addingTimeInterval(timeout)
        ) { [weak self] _ in
            self?.launch(urls, target: target, item: item, completion: completion)
        }
    }

    private func selectAndApply(_ configuration: DesktopConfiguration) {
        if app.settings.selectedConfigurationID != configuration.id {
            try? app.settingsService.selectConfiguration(id: configuration.id)
            app.saveSettings()
            app.collectionsController.refreshAll()
        }
        app.collectionActionsController.apply(configuration: configuration)
    }

    private func launch(
        _ urls: [URL],
        target: RoutedApplicationResolution,
        item: SwitcherItem,
        completion: @escaping (Bool) -> Void
    ) {
        let openConfiguration = NSWorkspace.OpenConfiguration()
        openConfiguration.activates = true
        openConfiguration.allowsRunningApplicationSubstitution = false
        let requiresExact = app.switcherCoordinator
            .appIdentityLookupController.switcherIdentityQuery(forStoredID: target.reference.id)
            .requiresExactApplicationInstance
        openConfiguration.createsNewApplicationInstance = requiresExact ||
            (!target.isParallShortcut && resolver.hasSiblingProcessSharingBundleURL(for: target))

        let completionHandler: (NSRunningApplication?, Error?) -> Void = { [weak self] application, error in
            DispatchQueue.main.async {
                guard let self else {
                    completion(false)
                    return
                }
                if let application, error == nil {
                    self.app.switcherCoordinator.activationController.markSwitcherItemUsed(
                        item,
                        applicationOverride: application
                    )
                    completion(true)
                    return
                }
                if !urls.isEmpty,
                   let liveApplication = self.resolver.runningApplication(for: target) ??
                    application.flatMap({ $0.isTerminated ? nil : $0 }) {
                    self.app.appleEventURLDeliveryService.deliverURLs(
                        urls,
                        to: liveApplication,
                        appName: target.reference.name,
                        launchURL: target.launchURL,
                        allowWorkspaceFallback: !target.isParallShortcut
                    ) { [weak self, liveApplication] result in
                        if result.succeeded {
                            self?.app.switcherCoordinator.activationController.markSwitcherItemUsed(
                                item,
                                applicationOverride: liveApplication
                            )
                        }
                        completion(result.succeeded)
                    }
                    return
                }
                if let error {
                    self.app.setStatus(
                        "Could not open \(target.reference.name): \(error.localizedDescription)",
                        isError: true
                    )
                }
                completion(false)
            }
        }

        if urls.isEmpty {
            NSWorkspace.shared.openApplication(
                at: target.launchURL,
                configuration: openConfiguration,
                completionHandler: completionHandler
            )
        } else {
            NSWorkspace.shared.open(
                urls,
                withApplicationAt: target.launchURL,
                configuration: openConfiguration,
                completionHandler: completionHandler
            )
        }
    }
}
