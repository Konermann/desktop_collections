import AppKit
import Foundation

final class LinkRoutingSettingsController: NSObject {
    private static let automaticFamilyKey = "__spacesets_automatic_browser_family__"
    private static let automaticBrowserKey = "__spacesets_automatic_browser__"

    private unowned let app: AppCoordinator
    private weak var enabledSwitch: NSSwitch?
    private weak var statusLabel: NSTextField?
    private weak var familyPopup: NSPopUpButton?
    private weak var assignedFallbackSwitch: NSSwitch?
    private weak var collectionOverridesStack: NSStackView?
    private var popupReferencesByCollection: [UUID: [String: LinkBrowserReference]] = [:]

    init(app: AppCoordinator) {
        self.app = app
    }

    func makeLinksTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("Web Links"))

        let enabledSwitch = settingsSwitch(target: self, action: #selector(toggleLinkRouting(_:)))
        self.enabledSwitch = enabledSwitch
        stack.addArrangedSubview(switchRow(
            "Route Web Links by Collection",
            switchControl: enabledSwitch,
            toolTip: "Make SpaceSets the HTTP and HTTPS handler and route links using the active collection."
        ))

        let familyRow = horizontalRow()
        let familyLabel = copyableLabel("Default Browser Family")
        familyLabel.alignment = .right
        familyLabel.widthAnchor.constraint(equalToConstant: 180).isActive = true
        familyLabel.toolTip = "Choose the browser family SpaceSets should look for in every collection before considering other assigned browsers."
        let familyPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        familyPopup.widthAnchor.constraint(equalToConstant: 300).isActive = true
        familyPopup.target = self
        familyPopup.action = #selector(changePreferredFamily(_:))
        familyPopup.toolTip = familyLabel.toolTip
        self.familyPopup = familyPopup
        familyRow.addArrangedSubview(familyLabel)
        familyRow.addArrangedSubview(familyPopup)
        stack.addArrangedSubview(familyRow)

        let assignedFallbackSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleAssignedBrowserFallback(_:))
        )
        self.assignedFallbackSwitch = assignedFallbackSwitch
        stack.addArrangedSubview(switchRow(
            "Use Another Browser Assigned to the Collection",
            switchControl: assignedFallbackSwitch,
            toolTip: "When the preferred browser family is unavailable in a collection, use another browser assigned to that collection before falling back outside it."
        ))

        let statusLabel = copyableLabel("")
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 3
        statusLabel.lineBreakMode = .byWordWrapping
        self.statusLabel = statusLabel
        stack.addArrangedSubview(statusLabel)

        let overridesHeader = horizontalRow()
        overridesHeader.addArrangedSubview(sectionTitle("Collection Browsers"))
        let refreshButton = NSButton(
            title: "Refresh Browsers",
            target: self,
            action: #selector(refreshBrowsers(_:))
        )
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "Rescan installed browsers and Parall shortcuts."
        overridesHeader.addArrangedSubview(refreshButton)
        stack.addArrangedSubview(overridesHeader)

        let collectionOverridesStack = NSStackView()
        collectionOverridesStack.orientation = .vertical
        collectionOverridesStack.alignment = .leading
        collectionOverridesStack.spacing = 8
        self.collectionOverridesStack = collectionOverridesStack
        stack.addArrangedSubview(collectionOverridesStack)

        refreshControls()
        return makeTabContainer(stack)
    }

    func refreshControls() {
        refreshRoutingState()
        refreshPreferredFamily()
        assignedFallbackSwitch?.state =
            (app.settings.linkRoutingUseAnyAssignedBrowserFallback ?? true) ? .on : .off
        refreshCollectionOverrides()
    }

    func refreshCollectionOverrides() {
        guard let stack = collectionOverridesStack else {
            return
        }
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        popupReferencesByCollection.removeAll()

        let sharedBrowsers = app.settings.configurations.first.map {
            app.linkRoutingController.resolver.availableBrowsers(for: $0)
        } ?? []
        for configuration in app.settings.configurations {
            stack.addArrangedSubview(
                makeCollectionBrowserRow(configuration, browsers: sharedBrowsers)
            )
        }
    }

    private func refreshRoutingState() {
        let state = app.linkRoutingController.controlState()
        enabledSwitch?.state = state.isActive ? .on : .off
        enabledSwitch?.isEnabled = state.canChange
        statusLabel?.stringValue = state.statusText
    }

    private func refreshPreferredFamily() {
        guard let popup = familyPopup else {
            return
        }
        popup.removeAllItems()

        let baselineFamily = app.linkRoutingController.resolver.baselineBrowser()?.family
        let automaticTitle = baselineFamily.map {
            "Previous macOS Default (\(BrowserFamilyClassifier.displayName(for: $0)))"
        } ?? "Previous macOS Default"
        popup.addItem(withTitle: automaticTitle)
        popup.lastItem?.representedObject = Self.automaticFamilyKey

        var families = app.linkRoutingController.resolver.availableBrowserFamilies()
        if let selected = app.settings.linkRoutingPreferredBrowserFamily,
           !families.contains(selected) {
            families.append(selected)
            families.sort {
                BrowserFamilyClassifier.displayName(for: $0).localizedStandardCompare(
                    BrowserFamilyClassifier.displayName(for: $1)
                ) == .orderedAscending
            }
        }
        if !families.isEmpty {
            popup.menu?.addItem(.separator())
        }
        for family in families {
            popup.addItem(withTitle: BrowserFamilyClassifier.displayName(for: family))
            popup.lastItem?.representedObject = family
        }

        selectPopupItem(
            representedBy: app.settings.linkRoutingPreferredBrowserFamily ?? Self.automaticFamilyKey,
            in: popup
        )
    }

    private func makeCollectionBrowserRow(
        _ configuration: DesktopConfiguration,
        browsers: [LinkBrowserResolution]
    ) -> NSView {
        let block = NSStackView()
        block.orientation = .vertical
        block.alignment = .leading
        block.spacing = 5

        let collectionLabel = copyableLabel(configuration.name)
        collectionLabel.font = .systemFont(ofSize: 13, weight: .medium)
        collectionLabel.lineBreakMode = .byTruncatingTail
        block.addArrangedSubview(collectionLabel)

        let browserRow = horizontalRow()
        let browserLabel = copyableLabel("Browser")
        browserLabel.alignment = .right
        browserLabel.widthAnchor.constraint(equalToConstant: 90).isActive = true
        browserLabel.toolTip = "Choose an exact browser app for this collection or keep the global automatic behavior."

        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.identifier = NSUserInterfaceItemIdentifier(configuration.id.uuidString)
        popup.widthAnchor.constraint(equalToConstant: 360).isActive = true
        popup.target = self
        popup.action = #selector(changeCollectionBrowser(_:))
        popup.toolTip = browserLabel.toolTip

        let automaticBrowser = app.linkRoutingController.resolver.automaticBrowser(for: configuration)
        let automaticTitle = automaticBrowser.map { "Automatic (\($0.reference.name))" } ?? "Automatic"
        popup.addItem(withTitle: automaticTitle)
        popup.lastItem?.representedObject = Self.automaticBrowserKey

        if !browsers.isEmpty {
            popup.menu?.addItem(.separator())
        }
        var referencesByKey: [String: LinkBrowserReference] = [:]
        for browser in browsers {
            let key = popupKey(for: browser.reference)
            referencesByKey[key] = browser.reference
            popup.addItem(withTitle: browserMenuTitle(browser.reference, configuration: configuration))
            popup.lastItem?.representedObject = key
            popup.lastItem?.image = browserIcon(at: browser.launchURL)
        }

        if let explicit = configuration.preferredBrowser {
            let key = popupKey(for: explicit)
            if referencesByKey[key] == nil {
                referencesByKey[key] = explicit
                popup.addItem(withTitle: "Missing: \(explicit.name)")
                popup.lastItem?.representedObject = key
            }
            selectPopupItem(representedBy: key, in: popup)
        } else {
            selectPopupItem(representedBy: Self.automaticBrowserKey, in: popup)
        }
        popupReferencesByCollection[configuration.id] = referencesByKey

        browserRow.addArrangedSubview(browserLabel)
        browserRow.addArrangedSubview(popup)
        block.addArrangedSubview(browserRow)

        let modeRow = horizontalRow()
        let modeLabel = copyableLabel("Opening")
        modeLabel.alignment = .right
        modeLabel.widthAnchor.constraint(equalToConstant: 90).isActive = true
        modeLabel.toolTip = "Choose whether this collection uses a separate browser app or a window in one shared browser process."
        let modePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        modePopup.identifier = NSUserInterfaceItemIdentifier(configuration.id.uuidString)
        modePopup.widthAnchor.constraint(equalToConstant: 360).isActive = true
        modePopup.target = self
        modePopup.action = #selector(changeCollectionBrowserOpeningMode(_:))
        modePopup.toolTip = modeLabel.toolTip
        for mode in BrowserOpeningMode.allCases {
            modePopup.addItem(withTitle: mode.title)
            modePopup.lastItem?.representedObject = mode.rawValue
        }
        selectPopupItem(
            representedBy: configuration.effectiveBrowserOpeningMode.rawValue,
            in: modePopup
        )
        modeRow.addArrangedSubview(modeLabel)
        modeRow.addArrangedSubview(modePopup)
        block.addArrangedSubview(modeRow)
        return block
    }

    @objc private func toggleLinkRouting(_ sender: NSSwitch) {
        app.linkRoutingController.setRoutingEnabled(sender.state == .on)
    }

    @objc private func changePreferredFamily(_ sender: NSPopUpButton) {
        guard let key = sender.selectedItem?.representedObject as? String else {
            return
        }
        let family = key == Self.automaticFamilyKey ? nil : key
        app.settingsService.setLinkRoutingPreferredBrowserFamily(family)
        app.saveSettings()
        refreshControls()
        app.setStatus(family.map {
            "Preferred browser set to \(BrowserFamilyClassifier.displayName(for: $0))."
        } ?? "Preferred browser follows the previous macOS default.")
    }

    @objc private func toggleAssignedBrowserFallback(_ sender: NSSwitch) {
        let enabled = sender.state == .on
        app.settingsService.setLinkRoutingUseAnyAssignedBrowserFallback(enabled)
        app.saveSettings()
        refreshCollectionOverrides()
        app.setStatus(enabled
            ? "Other assigned browsers may be used when the preferred browser is unavailable."
            : "Automatic routing now stays with the preferred browser family.")
    }

    @objc private func changeCollectionBrowser(_ sender: NSPopUpButton) {
        guard let identifier = sender.identifier?.rawValue,
              let configurationID = UUID(uuidString: identifier),
              let index = app.settings.configurations.firstIndex(where: { $0.id == configurationID }),
              let key = sender.selectedItem?.representedObject as? String else {
            return
        }
        let browser = key == Self.automaticBrowserKey
            ? nil
            : popupReferencesByCollection[configurationID]?[key]
        do {
            try app.settingsService.setPreferredBrowser(browser, configurationIndex: index)
            app.saveSettings()
            refreshCollectionOverrides()
            let collectionName = app.settings.configurations[index].name
            app.setStatus(browser.map {
                "\($0.name) will open links for \(collectionName)."
            } ?? "\(collectionName) now uses automatic browser routing.")
        } catch {
            app.setStatus("Could not update the collection browser.", isError: true)
        }
    }

    @objc private func changeCollectionBrowserOpeningMode(_ sender: NSPopUpButton) {
        guard let identifier = sender.identifier?.rawValue,
              let configurationID = UUID(uuidString: identifier),
              let index = app.settings.configurations.firstIndex(where: { $0.id == configurationID }),
              let rawValue = sender.selectedItem?.representedObject as? String,
              let mode = BrowserOpeningMode(rawValue: rawValue) else {
            return
        }

        do {
            try app.settingsService.setBrowserOpeningMode(mode, configurationIndex: index)
            app.saveSettings()
            app.setStatus(mode.statusText)
        } catch {
            app.setStatus("Could not update the browser opening mode.", isError: true)
        }
    }

    @objc private func refreshBrowsers(_ sender: Any?) {
        app.switcherCoordinator.appIdentityCacheController.clearSwitcherAppIdentityCaches()
        refreshControls()
        app.setStatus("Browser list refreshed.")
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
