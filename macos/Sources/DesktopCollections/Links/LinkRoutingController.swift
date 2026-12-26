import AppKit
import Foundation

final class LinkRoutingController: NSObject {
    private unowned let app: AppCoordinator
    lazy var resolver = LinkBrowserResolver(app: app)
    private lazy var deliveryExecutor = WebLinkDeliveryExecutor(app: app, resolver: resolver)
    private let defaultHandler = DefaultURLHandlerBinding(schemes: ["http", "https"])

    init(app: AppCoordinator) {
        self.app = app
    }

    func prepareForRuntime() {
        defaultHandler.prepare()
        app.linkRoutingSettingsController.refreshControls()
    }

    func handle(_ url: URL, in configuration: DesktopConfiguration?, completion: @escaping () -> Void) {
        if app.settings.sanitizeIncomingAppLinks ?? true {
            do {
                try IncomingLinkPolicy.validateBrowserURL(url)
            } catch {
                app.linkAlertController.report(url, error)
                completion()
                return
            }
        }
        guard let configuration,
              let browser = resolver.preferredBrowser(for: configuration) else {
            openWithPreviousBrowser(url, completion: completion)
            return
        }
        desktopCollectionsDebugLog(
            "routing \(url.isFileURL ? "local page" : "web link") collection=\(configuration.name) browser=\(browser.reference.name) parall=\(browser.isParallShortcut)",
            category: "Links"
        )
        deliveryExecutor.open(url, with: browser, configuration: configuration, completion: completion)
    }

    /// For links that belong to no collection.
    func openWithPreviousBrowser(_ url: URL, completion: @escaping () -> Void) {
        guard let browser = resolver.baselineBrowser() else {
            app.linkAlertController.report(url, "No browser is installed.")
            completion()
            return
        }
        desktopCollectionsDebugLog("opening a link without a collection browser=\(browser.reference.name)", category: "Links")
        NSWorkspace.shared.open(
            [url],
            withApplicationAt: browser.launchURL,
            configuration: NSWorkspace.OpenConfiguration()
        ) { [weak self] _, error in
            DispatchQueue.main.async {
                if let error {
                    self?.app.linkAlertController.report(url, error)
                }
                completion()
            }
        }
    }

    func controlState() -> LinkRoutingControlState {
        if let pendingState = defaultHandler.pendingControlState(
            enablingStatus: "Enabling collection-aware web links...",
            disablingStatus: "Restoring the previous web link handler..."
        ) {
            return pendingState
        }
        let httpIsDesktopCollections = defaultHandler.isCurrentApplicationHandler(for: "http")
        let httpsIsDesktopCollections = defaultHandler.isCurrentApplicationHandler(for: "https")
        let statusText: String
        if httpIsDesktopCollections && httpsIsDesktopCollections {
            statusText = "Active. Web links and local web pages open in the browser of the collection you see."
        } else if httpIsDesktopCollections || httpsIsDesktopCollections {
            statusText = "Partially active. Toggle routing off and on to repair the HTTP/HTTPS association."
        } else {
            let handlerName = defaultHandler(for: "https")
                .map { resolver.reference(for: $0) }?.name ?? "the current default browser"
            statusText = "Inactive. Web links currently open with \(handlerName)."
        }
        return LinkRoutingControlState(
            isActive: httpIsDesktopCollections && httpsIsDesktopCollections,
            canChange: defaultHandler.canChange,
            statusText: statusText
        )
    }

    func setRoutingEnabled(_ enabled: Bool) {
        if enabled {
            enableLinkRouting()
        } else {
            disableLinkRouting()
        }
    }

    private func enableLinkRouting() {
        guard defaultHandler.canChange else {
            return
        }
        if let currentBrowser = resolver.currentSystemBrowser(),
           !RoutedApplicationPathPolicy.isDesktopCollections(currentBrowser.launchURL) {
            app.settingsService.setLinkRoutingFallbackBrowser(currentBrowser.reference)
            app.saveSettings()
        }
        defaultHandler.change(
            to: Bundle.main.bundleURL,
            routingEnabled: true,
            stateDidChange: { [weak self] in
                self?.app.linkRoutingSettingsController.refreshWebRoutingState()
            }
        ) { [weak self] error in
            guard let self else {
                return
            }
            if let error {
                self.app.setStatus("Could not enable link routing: \(error.localizedDescription)", isError: true)
            } else {
                self.app.setStatus("Collection-aware link routing enabled.")
            }
        }
    }

    private func disableLinkRouting() {
        guard defaultHandler.canChange else {
            return
        }
        guard let fallback = resolver.baselineBrowser() else {
            app.setStatus("No previous browser is available to restore.", isError: true)
            app.linkRoutingSettingsController.refreshWebRoutingState()
            return
        }
        defaultHandler.change(
            to: fallback.launchURL,
            routingEnabled: false,
            stateDidChange: { [weak self] in
                self?.app.linkRoutingSettingsController.refreshWebRoutingState()
            }
        ) { [weak self] error in
            guard let self else {
                return
            }
            if let error {
                self.app.setStatus("Could not restore \(fallback.reference.name): \(error.localizedDescription)", isError: true)
            } else {
                self.app.setStatus("Restored \(fallback.reference.name) as the default browser.")
            }
        }
    }

    private func defaultHandler(for scheme: String) -> URL? {
        defaultHandler.defaultApplicationURL(for: scheme)
    }
}
