import AppKit
import Foundation

final class LinkRoutingController: NSObject {
    private struct PendingWebLinkRequest {
        var urls: [URL]
        var completion: () -> Void
    }

    private unowned let app: AppCoordinator
    lazy var resolver = LinkBrowserResolver(app: app)
    private lazy var deliveryExecutor = WebLinkDeliveryExecutor(app: app, resolver: resolver)
    private let defaultHandler = DefaultURLHandlerBinding(schemes: ["http", "https"])
    private var pendingRequests: [PendingWebLinkRequest] = []
    private var isPrepared = false

    init(app: AppCoordinator) {
        self.app = app
    }

    func prepareForRuntime() {
        isPrepared = true
        defaultHandler.prepare()
        app.linkRoutingSettingsController.refreshControls()
        guard !pendingRequests.isEmpty else {
            return
        }
        let queued = pendingRequests
        pendingRequests.removeAll()
        drainPendingRequests(queued, index: 0)
    }

    func handle(_ urls: [URL], completion: (() -> Void)? = nil) {
        var didComplete = false
        let finish: () -> Void = {
            guard !didComplete else {
                return
            }
            didComplete = true
            completion?()
        }

        let sanitize = app.settings.sanitizeIncomingAppLinks ?? true
        let webURLs = urls.filter { url in
            guard let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return false
            }
            if sanitize {
                do {
                    try IncomingLinkPolicy.validateWebURL(url)
                } catch {
                    let reason = (error as? LocalizedError)?.errorDescription ?? "Invalid web link."
                    desktopCollectionsDebugLog("rejected web link reason=\(reason)", category: "Links")
                    app.setStatus("Rejected web link: \(reason)", isError: true)
                    return false
                }
            }
            return true
        }
        guard !webURLs.isEmpty else {
            finish()
            return
        }
        guard isPrepared else {
            pendingRequests.append(PendingWebLinkRequest(urls: webURLs, completion: finish))
            return
        }
        route(webURLs, completion: finish)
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
            statusText = "Active. New web links follow the browser preference of the selected collection."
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

    private var selectedConfiguration: DesktopConfiguration? {
        guard let selectedID = app.settings.selectedConfigurationID else {
            return nil
        }
        return app.settings.configurations.first { $0.id == selectedID }
    }

    private func drainPendingRequests(_ requests: [PendingWebLinkRequest], index: Int) {
        guard index < requests.count else {
            return
        }
        let request = requests[index]
        route(request.urls) { [weak self] in
            request.completion()
            self?.drainPendingRequests(requests, index: index + 1)
        }
    }

    private func route(_ urls: [URL], completion: @escaping () -> Void) {
        guard let configuration = selectedConfiguration,
              let browser = resolver.preferredBrowser(for: configuration) else {
            app.setStatus("No browser is available for the selected collection.", isError: true)
            completion()
            return
        }

        desktopCollectionsDebugLog(
            "routing web links count=\(urls.count) collection=\(configuration.name) browser=\(browser.reference.name) parall=\(browser.isParallShortcut)",
            category: "Links"
        )
        deliveryExecutor.open(
            urls,
            with: browser,
            configuration: configuration,
            allowFallback: true,
            startTime: Date(),
            completion: completion
        )
    }

    private func enableLinkRouting() {
        guard defaultHandler.canChange else {
            return
        }
        if let currentBrowser = resolver.currentSystemBrowser(),
           !resolver.isDesktopCollections(currentBrowser.launchURL) {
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
