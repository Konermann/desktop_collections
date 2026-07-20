import AppKit
import Foundation

struct LinkRoutingControlState {
    var isActive: Bool
    var canChange: Bool
    var statusText: String
}

final class LinkRoutingController: NSObject {
    private unowned let app: AppCoordinator
    lazy var resolver = LinkBrowserResolver(app: app)
    private let defaultHandlerService = DefaultURLHandlerService(schemes: ["http", "https"])
    private var pendingURLs: [URL] = []
    private var isPrepared = false
    private var isChangingDefaultHandler = false
    private var pendingRoutingEnabledState: Bool?

    init(app: AppCoordinator) {
        self.app = app
    }

    func prepareForRuntime() {
        isPrepared = true
        defaultHandlerService.register(Bundle.main.bundleURL)
        migrateLegacyDefaultHandlersIfNeeded()
        app.linkRoutingSettingsController.refreshControls()
        guard !pendingURLs.isEmpty else {
            return
        }
        let urls = pendingURLs
        pendingURLs.removeAll()
        route(urls)
    }

    func handle(_ urls: [URL]) {
        let webURLs = urls.filter { url in
            guard let scheme = url.scheme?.lowercased() else {
                return false
            }
            return scheme == "http" || scheme == "https"
        }
        guard !webURLs.isEmpty else {
            return
        }
        guard isPrepared else {
            pendingURLs.append(contentsOf: webURLs)
            return
        }
        route(webURLs)
    }

    func controlState() -> LinkRoutingControlState {
        if let pendingRoutingEnabledState {
            return LinkRoutingControlState(
                isActive: pendingRoutingEnabledState,
                canChange: false,
                statusText: pendingRoutingEnabledState
                    ? "Enabling collection-aware web links..."
                    : "Restoring the previous web link handler..."
            )
        }
        let httpIsDesktopCollections = defaultHandlerService.isDefaultHandler(
            Bundle.main.bundleURL,
            for: "http"
        )
        let httpsIsDesktopCollections = defaultHandlerService.isDefaultHandler(
            Bundle.main.bundleURL,
            for: "https"
        )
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
            canChange: !isChangingDefaultHandler,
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

    private func route(_ urls: [URL]) {
        guard let configuration = selectedConfiguration,
              let browser = resolver.preferredBrowser(for: configuration) else {
            app.setStatus("No browser is available for the selected collection.", isError: true)
            return
        }

        desktopCollectionsDebugLog(
            "routing web links count=\(urls.count) collection=\(configuration.name) browser=\(browser.reference.name)",
            category: "Links"
        )
        open(
            urls,
            with: browser,
            configuration: configuration,
            allowFallback: true
        )
    }

    private func open(
        _ urls: [URL],
        with browser: LinkBrowserResolution,
        configuration: DesktopConfiguration,
        allowFallback: Bool
    ) {
        let runningApplication = resolver.runningApplication(for: browser)
        let usesCollectionWindows = app.collectionWindowController.usesWindowPerCollectionBehavior(
            id: browser.reference.id,
            launchURL: browser.launchURL
        )
        if usesCollectionWindows {
            openInCollectionWindow(
                urls,
                with: browser,
                configuration: configuration,
                runningApplication: runningApplication,
                allowFallback: allowFallback
            )
            return
        }

        switch LinkRoutingPolicy.openStrategy(hasRunningApplication: runningApplication != nil) {
        case .runningProcess:
            guard let runningApplication else {
                return
            }
            deliver(
                urls,
                to: runningApplication,
                browser: browser,
                configuration: configuration,
                attemptsRemaining: 24
            )
        case .launchApplication:
            launch(
                urls,
                with: browser,
                configuration: configuration,
                allowFallback: allowFallback
            )
        }
    }

    private func openInCollectionWindow(
        _ urls: [URL],
        with browser: LinkBrowserResolution,
        configuration: DesktopConfiguration,
        runningApplication: NSRunningApplication?,
        allowFallback: Bool
    ) {
        guard let runningApplication else {
            launch(
                urls,
                with: browser,
                configuration: configuration,
                allowFallback: allowFallback
            )
            return
        }

        let windowController = app.collectionWindowController
        let visibleWindowFocus = windowController.focusPreferredVisibleWindow(
            for: runningApplication,
            in: configuration
        )
        if visibleWindowFocus.hasVisibleWindow == true {
            deliver(
                urls,
                to: runningApplication,
                browser: browser,
                configuration: configuration,
                shouldActivateApplication: !visibleWindowFocus.didFocus,
                attemptsRemaining: 24
            )
            return
        }

        let presence = windowController.windowPresence(
            for: runningApplication,
            in: configuration
        )
        let hasVisibleWindow = visibleWindowFocus.hasVisibleWindow ?? app.switcherCoordinator
            .activationService.applicationHasVisibleNormalWindow(runningApplication)
        let action = CollectionWindowPolicy.action(
            isEnabled: true,
            hasRunningApplication: true,
            windowPresence: presence,
            hasVisibleWindow: hasVisibleWindow,
            context: .linkRouting
        )

        if action == .createWindow {
            let requested = windowController.openNewWindow(
                appName: browser.reference.name,
                application: runningApplication,
                configuration: configuration,
                urls: urls
            ) { [weak self, runningApplication] succeeded in
                guard let self else {
                    return
                }
                if succeeded {
                    self.app.switcherCoordinator.activationController
                        .markApplicationUsed(runningApplication)
                } else {
                    self.app.setStatus(
                        "Could not create a \(browser.reference.name) window on \(configuration.name).",
                        isError: true
                    )
                }
            }
            if !requested {
                app.setStatus(
                    "Could not send the new-window command to \(browser.reference.name).",
                    isError: true
                )
            }
            return
        }

        var shouldActivateApplication = true
        if action == .reuseWindow {
            shouldActivateApplication = !windowController.focusExistingWindow(
                for: runningApplication,
                in: configuration
            )
        }
        deliver(
            urls,
            to: runningApplication,
            browser: browser,
            configuration: configuration,
            shouldActivateApplication: shouldActivateApplication,
            attemptsRemaining: 24
        )
    }

    private func deliver(
        _ urls: [URL],
        to application: NSRunningApplication,
        browser: LinkBrowserResolution,
        configuration: DesktopConfiguration,
        shouldActivateApplication: Bool = true,
        attemptsRemaining: Int
    ) {
        if application.isTerminated {
            launch(
                urls,
                with: browser,
                configuration: configuration,
                allowFallback: true
            )
            return
        }

        if app.switcherCoordinator.activationService.openURLs(urls, in: application) {
            if shouldActivateApplication {
                if application.isHidden {
                    _ = application.unhide()
                }
                _ = application.activate(options: [])
            }
            app.switcherCoordinator.activationController.markApplicationUsed(application)
            desktopCollectionsDebugLog(
                "delivered web links to running browser name=\(browser.reference.name) pid=\(application.processIdentifier)",
                category: "Links"
            )
            return
        }

        guard attemptsRemaining > 0 else {
            app.setStatus(
                "Could not send the link to the running \(browser.reference.name) process.",
                isError: true
            )
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self, application] in
            self?.deliver(
                urls,
                to: application,
                browser: browser,
                configuration: configuration,
                shouldActivateApplication: shouldActivateApplication,
                attemptsRemaining: attemptsRemaining - 1
            )
        }
    }

    private func launch(
        _ urls: [URL],
        with browser: LinkBrowserResolution,
        configuration: DesktopConfiguration,
        allowFallback: Bool
    ) {
        let openConfiguration = NSWorkspace.OpenConfiguration()
        openConfiguration.activates = true
        openConfiguration.createsNewApplicationInstance = false
        openConfiguration.allowsRunningApplicationSubstitution = false
        openConfiguration.arguments = urls.map(\.absoluteString)
        NSWorkspace.shared.openApplication(
            at: browser.launchURL,
            configuration: openConfiguration
        ) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self, let error else {
                    return
                }
                if allowFallback,
                   let fallback = self.resolver.baselineBrowser(),
                   fallback.key != browser.key {
                    desktopCollectionsDebugLog(
                        "browser route failed browser=\(browser.reference.name) error=\(error.localizedDescription); trying fallback=\(fallback.reference.name)",
                        category: "Links"
                    )
                    self.open(
                        urls,
                        with: fallback,
                        configuration: configuration,
                        allowFallback: false
                    )
                    return
                }
                self.app.setStatus(
                    "Could not open the link with \(browser.reference.name): \(error.localizedDescription)",
                    isError: true
                )
            }
        }
    }

    private func enableLinkRouting() {
        guard !isChangingDefaultHandler else {
            return
        }
        if let currentBrowser = resolver.currentSystemBrowser(),
           !resolver.isDesktopCollections(currentBrowser.launchURL) {
            app.settingsService.setLinkRoutingFallbackBrowser(currentBrowser.reference)
            app.saveSettings()
        }
        setDefaultHandlers(to: Bundle.main.bundleURL, routingEnabled: true) { [weak self] error in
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

    private func migrateLegacyDefaultHandlersIfNeeded() {
        let hasLegacyHandler = ["http", "https"].contains { scheme in
            let identifierIsLegacy = defaultHandlerService.defaultBundleIdentifier(for: scheme).map {
                resolver.isLegacyDesktopCollections(bundleIdentifier: $0)
            } ?? false
            let URLIsLegacy = defaultHandler(for: scheme).map(resolver.isLegacyDesktopCollections) ?? false
            return identifierIsLegacy || URLIsLegacy
        }
        guard hasLegacyHandler else {
            return
        }

        setDefaultHandlers(to: Bundle.main.bundleURL, routingEnabled: true) { [weak self] error in
            guard let self else {
                return
            }
            if let error {
                self.app.setStatus(
                    "Could not migrate collection-aware link routing: \(error.localizedDescription)",
                    isError: true
                )
            } else {
                self.app.setStatus("Collection-aware link routing migrated to Desktop Collections.")
            }
        }
    }

    private func disableLinkRouting() {
        guard !isChangingDefaultHandler else {
            return
        }
        guard let fallback = resolver.baselineBrowser() else {
            app.setStatus("No previous browser is available to restore.", isError: true)
            app.linkRoutingSettingsController.refreshWebRoutingState()
            return
        }
        setDefaultHandlers(to: fallback.launchURL, routingEnabled: false) { [weak self] error in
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

    private func setDefaultHandlers(
        to applicationURL: URL,
        routingEnabled: Bool,
        completion: @escaping (Error?) -> Void
    ) {
        isChangingDefaultHandler = true
        pendingRoutingEnabledState = routingEnabled
        app.linkRoutingSettingsController.refreshWebRoutingState()
        defaultHandlerService.setDefaultHandlers(to: applicationURL) { [weak self] error in
            self?.finishChangingDefaultHandler(error: error, completion: completion)
        }
    }

    private func finishChangingDefaultHandler(error: Error?, completion: (Error?) -> Void) {
        isChangingDefaultHandler = false
        pendingRoutingEnabledState = nil
        app.linkRoutingSettingsController.refreshWebRoutingState()
        completion(error)
    }

    private func defaultHandler(for scheme: String) -> URL? {
        defaultHandlerService.defaultApplicationURL(for: scheme)
    }

}
