import AppKit
import Foundation

/// Hands links and files to an app: in the right collection, and whether it runs already or not.
final class ApplicationLinkDeliveryService {
    private unowned let app: AppCoordinator
    private let resolver: RoutedApplicationResolver

    init(app: AppCoordinator, resolver: RoutedApplicationResolver) {
        self.app = app
        self.resolver = resolver
    }

    /// - Parameters:
    ///   - urls: Without any, the app only comes to the front.
    ///   - configuration: The collection to show first, if the links belong to one.
    func deliver(
        _ urls: [URL],
        to target: RoutedApplicationResolution,
        in configuration: DesktopConfiguration?,
        completion: @escaping (LinkDeliveryResult) -> Void
    ) {
        app.switcherCoordinator.usageController.leave(app.switcherCoordinator.activationService.capturePreviousApplication())
        let runningApplication = resolver.runningApplication(for: target)
        let item = SwitcherItem(
            id: target.reference.id,
            name: target.reference.name,
            application: runningApplication,
            launchURL: target.launchURL,
            iconPath: target.launchURL.path
        )
        guard let runningApplication else {
            show(configuration) { [weak self] in
                self?.launch(target, opening: urls, item: item, completion: completion)
            }
            return
        }

        let finish: (LinkDeliveryResult) -> Void = { [weak self] result in
            guard result == .processTerminated, let self else {
                completion(result)
                return
            }
            self.launch(target, opening: urls, item: item, completion: completion)
        }
        guard let configuration else {
            app.collectionWindowController.urlDeliveryService.deliver(
                urls,
                to: runningApplication,
                appName: target.reference.name,
                completion: finish
            )
            return
        }
        if var plan = app.collectionWindowController.switcherPlan(
            for: item,
            application: runningApplication,
            configuration: configuration
        ) {
            plan.payloadURLs = urls
            app.collectionWindowController.applyConfiguration(for: plan)
            app.collectionWindowController.performSwitcherPlan(plan) { finish($0.result) }
            return
        }
        app.switcherCoordinator.transitionController.activateExistingApplication(
            runningApplication,
            item: item,
            configuration: configuration
        ) { [weak self] _ in
            // Deliver in any case: an unfinished desktop switch must not swallow the link.
            guard let self, !runningApplication.isTerminated else {
                finish(.processTerminated)
                return
            }
            self.app.appleEventURLDeliveryService.deliverURLs(
                urls,
                to: runningApplication,
                appName: target.reference.name,
                completion: finish
            )
        }
    }

    private func show(_ configuration: DesktopConfiguration?, completion: @escaping () -> Void) {
        guard let configuration else {
            completion()
            return
        }
        if app.settings.selectedConfigurationID != configuration.id {
            try? app.settingsService.selectConfiguration(id: configuration.id)
            app.saveSettings()
            app.settingsWindowCoordinator.refreshIfVisible()
        }
        app.collectionActionsController.apply(configuration: configuration)
        guard !app.displays.isEmpty else {
            completion()
            return
        }
        let timeout = max(1.0, app.spacesAPI.missionControlWaitTime * 3)
        app.collectionWindowController.waitForConfiguration(
            configuration,
            deadline: Date().addingTimeInterval(timeout)
        ) { _ in
            completion()
        }
    }

    private func launch(
        _ target: RoutedApplicationResolution,
        opening urls: [URL],
        item: SwitcherItem,
        completion: @escaping (LinkDeliveryResult) -> Void
    ) {
        let choice = app.switcherCoordinator.usageController.currentChoice
        app.applicationLinkLauncher.launch(target, opening: urls) { [weak self] result, application in
            if result.succeeded, let application {
                self?.app.switcherCoordinator.activationController.markSwitcherItemUsed(
                    item,
                    applicationOverride: application,
                    choice: choice
                )
            }
            completion(result)
        }
    }
}
