import AppKit

final class LinkRoutingController: NSObject {
    private static let schemes = ["http", "https"]

    private unowned let app: AppCoordinator
    let resolver: LinkBrowserResolver
    private let deliveryExecutor: WebLinkDeliveryExecutor
    private let defaultHandler: DefaultURLHandlerBinding

    init(app: AppCoordinator, registry: LinkTypeRegistry = .system) {
        self.app = app
        resolver = LinkBrowserResolver(app: app, registry: registry)
        deliveryExecutor = WebLinkDeliveryExecutor(app: app, resolver: resolver)
        defaultHandler = DefaultURLHandlerBinding(schemes: Self.schemes, registry: registry)
    }

    func prepareForRuntime() {
        defaultHandler.prepare()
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
        app.applicationLinkDeliveryService.deliver([url], to: browser.application, in: nil) { [weak self] result in
            if !result.succeeded {
                self?.app.linkAlertController.report(url, "\(browser.reference.name) did not open it. \(result.problem)")
            }
            completion()
        }
    }

    // MARK: Getting links

    func controlState() -> LinkRoutingControlState {
        if let pendingState = defaultHandler.pendingControlState() {
            return pendingState
        }
        let otherBrowsers = Self.schemes
            .filter { !defaultHandler.isCurrentApplicationHandler(for: $0) }
            .map { defaultHandler.defaultApplicationURL(for: $0).map(resolver.reference)?.name ?? "no app" }
        return LinkRoutingControlState(
            isActive: otherBrowsers.isEmpty,
            canChange: defaultHandler.canChange,
            statusText: LinkRoutingControlState.statusText(
                otherApps: Set(otherBrowsers).sorted(),
                isPartial: otherBrowsers.count < Self.schemes.count
            )
        )
    }

    /// For the welcome window, which can come back after a factory reset.
    func apply(isWanted: Bool) {
        if controlState().isActive != isWanted {
            setRoutingEnabled(isWanted)
        }
    }

    func setRoutingEnabled(_ enabled: Bool) {
        enabled ? takeOver() : giveBack()
    }

    private func takeOver() {
        guard defaultHandler.canChange else {
            return
        }
        if let currentBrowser = resolver.currentSystemBrowser(),
           !RoutedApplicationPathPolicy.isDesktopCollections(currentBrowser.launchURL) {
            app.settingsService.setLinkRoutingFallbackBrowser(currentBrowser.reference)
            app.saveSettings()
        }
        defaultHandler.takeOver(stateDidChange: refreshSettings) { [weak self] error in
            self?.didChange(error, message: "Web links follow your collections now.")
        }
    }

    private func giveBack() {
        guard defaultHandler.canChange else {
            return
        }
        guard let browser = resolver.baselineBrowser() else {
            app.setStatus("No other browser is installed.", isError: true)
            refreshSettings()
            return
        }
        defaultHandler.giveBack(
            to: Dictionary(uniqueKeysWithValues: Self.schemes.map { ($0, browser.launchURL) }),
            stateDidChange: refreshSettings
        ) { [weak self] error in
            self?.didChange(error, message: "Web links open in \(browser.reference.name) again.")
        }
    }

    private func refreshSettings() {
        app.settingsWindowCoordinator.refreshIfVisible()
    }

    private func didChange(_ error: Error?, message: String) {
        app.setStatus(
            error.map { "Could not change the default browser: \($0.localizedDescription)" } ?? message,
            isError: error != nil
        )
    }
}
