import AppKit
import Foundation

final class LinkRoutingController: NSObject {
    private static let automaticPopupKey = "__spacesets_automatic_browser__"

    private unowned let app: AppCoordinator
    private lazy var resolver = LinkBrowserResolver(app: app)
    private var popupReferencesByKey: [String: LinkBrowserReference] = [:]
    private var pendingURLs: [URL] = []
    private var isPrepared = false
    private var isChangingDefaultHandler = false

    init(app: AppCoordinator) {
        self.app = app
    }

    func prepareForRuntime() {
        isPrepared = true
        refreshSettingsControls()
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

    func makeCollectionBrowserRow() -> NSView {
        let row = horizontalRow()
        let label = formLabel("Link Browser")
        label.toolTip = "Choose a browser for this collection, or let SpaceSets prefer the original default-browser family and assigned apps."

        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.widthAnchor.constraint(equalToConstant: 270).isActive = true
        popup.target = self
        popup.action = #selector(changePreferredBrowser(_:))
        popup.toolTip = label.toolTip
        app.settingsUI.linkRouting.collectionBrowserPopup = popup

        row.addArrangedSubview(label)
        row.addArrangedSubview(popup)
        refreshCollectionBrowserControl()
        return row
    }

    func makeSettingsToggleRow() -> NSView {
        let toggle = settingsSwitch(target: self, action: #selector(toggleLinkRouting(_:)))
        app.settingsUI.linkRouting.enabledSwitch = toggle
        let row = switchRow(
            "Route Web Links by Collection",
            switchControl: toggle,
            toolTip: "Make SpaceSets the HTTP and HTTPS handler. SpaceSets then opens each link in the browser selected for the active collection."
        )
        refreshSettingsControls()
        return row
    }

    func makeSettingsStatusLabel() -> NSView {
        let label = copyableLabel("")
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        label.maximumNumberOfLines = 3
        label.lineBreakMode = .byWordWrapping
        app.settingsUI.linkRouting.statusLabel = label
        refreshSettingsControls()
        return label
    }

    func refreshCollectionBrowserControl() {
        guard let popup = app.settingsUI.linkRouting.collectionBrowserPopup else {
            return
        }
        popup.removeAllItems()
        popupReferencesByKey.removeAll()

        guard let configuration = selectedConfiguration else {
            popup.addItem(withTitle: "No collection selected")
            popup.isEnabled = false
            return
        }
        popup.isEnabled = true

        let automaticBrowser = resolver.automaticBrowser(for: configuration)
        let automaticTitle = automaticBrowser.map { "Automatic (\($0.reference.name))" } ?? "Automatic"
        popup.addItem(withTitle: automaticTitle)
        popup.lastItem?.representedObject = Self.automaticPopupKey

        let browsers = resolver.availableBrowsers(for: configuration)
        if !browsers.isEmpty {
            popup.menu?.addItem(.separator())
        }
        for browser in browsers {
            let key = popupKey(for: browser.reference)
            popupReferencesByKey[key] = browser.reference
            popup.addItem(withTitle: browserMenuTitle(browser.reference, configuration: configuration))
            popup.lastItem?.representedObject = key
            popup.lastItem?.image = browserIcon(at: browser.launchURL)
        }

        if let explicit = configuration.preferredBrowser {
            let explicitKey = popupKey(for: explicit)
            if popupReferencesByKey[explicitKey] == nil {
                popupReferencesByKey[explicitKey] = explicit
                popup.addItem(withTitle: "Missing: \(explicit.name)")
                popup.lastItem?.representedObject = explicitKey
            }
            selectPopupItem(representedBy: explicitKey, in: popup)
        } else {
            selectPopupItem(representedBy: Self.automaticPopupKey, in: popup)
        }
    }

    func refreshSettingsControls() {
        guard let toggle = app.settingsUI.linkRouting.enabledSwitch else {
            return
        }
        let httpIsSpaceSets = defaultHandler(for: "http").map { resolver.isSpaceSets($0) } ?? false
        let httpsIsSpaceSets = defaultHandler(for: "https").map { resolver.isSpaceSets($0) } ?? false
        toggle.state = httpIsSpaceSets && httpsIsSpaceSets ? .on : .off
        toggle.isEnabled = !isChangingDefaultHandler

        guard let statusLabel = app.settingsUI.linkRouting.statusLabel else {
            return
        }
        if httpIsSpaceSets && httpsIsSpaceSets {
            statusLabel.stringValue = "Active. New web links follow the browser preference of the selected collection."
        } else if httpIsSpaceSets || httpsIsSpaceSets {
            statusLabel.stringValue = "Partially active. Toggle routing off and on to repair the HTTP/HTTPS association."
        } else {
            let handlerName = defaultHandler(for: "https")
                .map { resolver.reference(for: $0) }?.name ?? "the current default browser"
            statusLabel.stringValue = "Inactive. Web links currently open with \(handlerName)."
        }
    }

    @objc func changePreferredBrowser(_ sender: NSPopUpButton) {
        guard let index = app.collectionsController.selectedConfigurationIndex,
              let key = sender.selectedItem?.representedObject as? String else {
            return
        }
        let browser = key == Self.automaticPopupKey ? nil : popupReferencesByKey[key]
        do {
            try app.settingsService.setPreferredBrowser(browser, configurationIndex: index)
            app.saveSettings()
            refreshCollectionBrowserControl()
            app.setStatus(browser.map { "\($0.name) will open links for this collection." } ?? "Browser selection set to Automatic.")
        } catch {
            app.setStatus("Could not update the collection browser.", isError: true)
        }
    }

    @objc func toggleLinkRouting(_ sender: NSSwitch) {
        if sender.state == .on {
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

        spacesetsDebugLog(
            "routing web links count=\(urls.count) collection=\(configuration.name) browser=\(browser.reference.name)",
            category: "Links"
        )
        open(urls, with: browser, allowFallback: true)
    }

    private func open(
        _ urls: [URL],
        with browser: LinkBrowserResolution,
        allowFallback: Bool
    ) {
        let runningApplication = resolver.runningApplication(for: browser)
        switch LinkRoutingPolicy.openStrategy(hasRunningApplication: runningApplication != nil) {
        case .runningProcess:
            guard let runningApplication else {
                return
            }
            deliver(
                urls,
                to: runningApplication,
                browser: browser,
                attemptsRemaining: 24
            )
        case .launchApplication:
            launch(urls, with: browser, allowFallback: allowFallback)
        }
    }

    private func deliver(
        _ urls: [URL],
        to application: NSRunningApplication,
        browser: LinkBrowserResolution,
        attemptsRemaining: Int
    ) {
        if application.isTerminated {
            launch(urls, with: browser, allowFallback: true)
            return
        }

        if app.switcherCoordinator.activationService.openWebURLs(urls, in: application) {
            if application.isHidden {
                _ = application.unhide()
            }
            _ = application.activate(options: [])
            app.switcherCoordinator.activationController.markApplicationUsed(application)
            spacesetsDebugLog(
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
                attemptsRemaining: attemptsRemaining - 1
            )
        }
    }

    private func launch(
        _ urls: [URL],
        with browser: LinkBrowserResolution,
        allowFallback: Bool
    ) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        configuration.allowsRunningApplicationSubstitution = false
        configuration.arguments = urls.map(\.absoluteString)
        NSWorkspace.shared.openApplication(
            at: browser.launchURL,
            configuration: configuration
        ) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self, let error else {
                    return
                }
                if allowFallback,
                   let fallback = self.resolver.baselineBrowser(),
                   fallback.key != browser.key {
                    spacesetsDebugLog(
                        "browser route failed browser=\(browser.reference.name) error=\(error.localizedDescription); trying fallback=\(fallback.reference.name)",
                        category: "Links"
                    )
                    self.open(urls, with: fallback, allowFallback: false)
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
           !resolver.isSpaceSets(currentBrowser.launchURL) {
            app.settingsService.setLinkRoutingFallbackBrowser(currentBrowser.reference)
            app.saveSettings()
        }
        setDefaultHandlers(to: Bundle.main.bundleURL) { [weak self] error in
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
        guard !isChangingDefaultHandler else {
            return
        }
        guard let fallback = resolver.baselineBrowser() else {
            app.setStatus("No previous browser is available to restore.", isError: true)
            refreshSettingsControls()
            return
        }
        setDefaultHandlers(to: fallback.launchURL) { [weak self] error in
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

    private func setDefaultHandlers(to applicationURL: URL, completion: @escaping (Error?) -> Void) {
        isChangingDefaultHandler = true
        refreshSettingsControls()
        NSWorkspace.shared.setDefaultApplication(
            at: applicationURL,
            toOpenURLsWithScheme: "http"
        ) { [weak self] httpError in
            guard let self else {
                return
            }
            guard httpError == nil else {
                DispatchQueue.main.async {
                    self.finishChangingDefaultHandler(error: httpError, completion: completion)
                }
                return
            }
            NSWorkspace.shared.setDefaultApplication(
                at: applicationURL,
                toOpenURLsWithScheme: "https"
            ) { [weak self] httpsError in
                DispatchQueue.main.async {
                    self?.finishChangingDefaultHandler(error: httpsError, completion: completion)
                }
            }
        }
    }

    private func finishChangingDefaultHandler(error: Error?, completion: (Error?) -> Void) {
        isChangingDefaultHandler = false
        refreshSettingsControls()
        completion(error)
    }

    private func defaultHandler(for scheme: String) -> URL? {
        URL(string: "\(scheme)://spacesets.invalid").flatMap {
            NSWorkspace.shared.urlForApplication(toOpen: $0)
        }
    }

    private func browserMenuTitle(
        _ browser: LinkBrowserReference,
        configuration: DesktopConfiguration
    ) -> String {
        let collectionApps = app.settings.switcherCollectionApps ?? [:]
        if (collectionApps[configuration.id.uuidString] ?? []).contains(where: { $0.id == browser.id }) {
            return "\(browser.name) - This Collection"
        }
        if (collectionApps[AppCoordinator.switcherEveryCollectionKey] ?? []).contains(where: { $0.id == browser.id }) {
            return "\(browser.name) - Every Collection"
        }
        if collectionApps.values.joined().contains(where: { $0.id == browser.id }) {
            return "\(browser.name) - Other Collection"
        }
        return browser.name
    }

    private func popupKey(for browser: LinkBrowserReference) -> String {
        browser.bundlePath?.lowercased() ?? browser.id.lowercased()
    }

    private func selectPopupItem(representedBy key: String, in popup: NSPopUpButton) {
        guard let item = popup.itemArray.first(where: { ($0.representedObject as? String) == key }) else {
            return
        }
        popup.select(item)
    }

    private func browserIcon(at applicationURL: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: applicationURL.path).copy() as? NSImage ?? NSImage()
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }
}
