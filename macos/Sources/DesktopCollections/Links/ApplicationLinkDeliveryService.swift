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
            selectAndApply(configuration)
            guard var plan = app.collectionWindowController.switcherPlan(
                for: item,
                application: runningApplication,
                configuration: configuration
            ) else {
                completion(false)
                return
            }
            plan.payloadURLs = urls
            plan.urlDeliveryMode = .applicationOpenEvent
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
                let delivered = urls.isEmpty || self.app.switcherCoordinator.activationService
                    .openURLs(urls, in: runningApplication)
                if delivered {
                    self.app.switcherCoordinator.activationController.markSwitcherItemUsed(
                        item,
                        applicationOverride: runningApplication
                    )
                }
                completion(delivered)
            }
            return
        }

        selectAndApply(configuration)
        let delay: TimeInterval = app.displays.isEmpty ? 0 : 0.18
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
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
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.allowsRunningApplicationSubstitution = false
        configuration.createsNewApplicationInstance = app.switcherCoordinator
            .appIdentityLookupController.switcherIdentityQuery(forStoredID: target.reference.id)
            .requiresExactApplicationInstance

        let completionHandler: (NSRunningApplication?, Error?) -> Void = { [weak self] application, error in
            DispatchQueue.main.async {
                guard let self else {
                    completion(false)
                    return
                }
                if let application {
                    self.app.switcherCoordinator.activationController.markSwitcherItemUsed(
                        item,
                        applicationOverride: application
                    )
                    completion(true)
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
                configuration: configuration,
                completionHandler: completionHandler
            )
        } else {
            NSWorkspace.shared.open(
                urls,
                withApplicationAt: target.launchURL,
                configuration: configuration,
                completionHandler: completionHandler
            )
        }
    }
}
