import AppKit
import Foundation

final class LinkRoutingSettingsController: NSObject {
    private static let automaticFamilyKey = "__desktopcollections_automatic_browser_family__"
    private static let automaticBrowserKey = "__desktopcollections_automatic_browser__"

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
        stack.addArrangedSubview(sectionTitle("Links"))
        addSettingsGroup(
            title: "Web Links",
            description: "Links open in the browser of the collection that you are in.",
            to: stack,
            content: addWebLinkControls
        )
        app.codeLinkSettingsController.addCodeSettingsGroup(to: stack)
        app.applicationLinkSettingsController.addSettingsGroups(to: stack)

        refreshControls()
        return makeTabContainer(stack)
    }

    private func addWebLinkControls(to stack: NSStackView) {
        let enabledSwitch = settingsSwitch(target: self, action: #selector(toggleLinkRouting(_:)))
        self.enabledSwitch = enabledSwitch
        stack.addArrangedSubview(switchRow(
            "Open Web Links in the Browser of the Collection",
            switchControl: enabledSwitch,
            toolTip: "Makes Desktop Collections the default browser. It passes each link on to a browser of your collection."
        ))

        let familyRow = horizontalRow()
        let familyLabel = copyableLabel("Preferred Browser")
        familyLabel.alignment = .right
        familyLabel.widthAnchor.constraint(equalToConstant: 180).isActive = true
        familyLabel.toolTip = "The browser to look for first in every collection."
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
            "If It Is Missing, Use Another Browser of the Collection",
            switchControl: assignedFallbackSwitch,
            toolTip: "On by default. Otherwise the preferred browser opens the link, even if it belongs to another collection."
        ))

        let statusLabel = copyableLabel("")
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 3
        statusLabel.lineBreakMode = .byWordWrapping
        self.statusLabel = statusLabel
        stack.addArrangedSubview(statusLabel)

        let overridesTitle = copyableLabel("Browser of Each Collection")
        overridesTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        stack.addArrangedSubview(overridesTitle)

        let collectionOverridesStack = intrinsicHeightVerticalStack(spacing: 8)
        self.collectionOverridesStack = collectionOverridesStack
        stack.addArrangedSubview(collectionOverridesStack)
    }

    func refreshControls() {
        // Somebody may have added a copy of a browser with Parall since the last look.
        app.switcherCoordinator.appIdentityService.parallShortcutAppsCache = nil
        refreshWebRoutingState()
        refreshPreferredFamily()
        assignedFallbackSwitch?.state =
            (app.settings.linkRoutingUseAnyAssignedBrowserFallback ?? true) ? .on : .off
        refreshCollectionOverrides()
        app.codeLinkSettingsController.refreshControls()
        app.applicationLinkSettingsController.refreshControls()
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

    func refreshWebRoutingState() {
        let state = app.linkRoutingController.controlState()
        let switchState: NSControl.StateValue = state.isActive ? .on : .off
        if enabledSwitch?.state != switchState {
            enabledSwitch?.state = switchState
        }
        statusLabel?.stringValue = state.statusText
    }

    private func refreshPreferredFamily() {
        guard let popup = familyPopup else {
            return
        }
        popup.removeAllItems()

        let baselineFamily = app.linkRoutingController.resolver.baselineBrowser()?.family
        let automaticTitle = baselineFamily.map {
            "Previous Default (\(BrowserFamilyClassifier.displayName(for: $0)))"
        } ?? "Previous Default"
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
        let row = horizontalRow()
        let collectionLabel = copyableLabel(configuration.name)
        collectionLabel.alignment = .right
        collectionLabel.widthAnchor.constraint(equalToConstant: 180).isActive = true
        row.addArrangedSubview(collectionLabel)

        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.identifier = NSUserInterfaceItemIdentifier(configuration.id.uuidString)
        popup.widthAnchor.constraint(equalToConstant: 360).isActive = true
        popup.target = self
        popup.action = #selector(changeCollectionBrowser(_:))
        popup.toolTip = "Automatic uses a browser of \(configuration.name). Choose one if there are several."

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

        row.addArrangedSubview(popup)
        return row
    }

    @objc private func toggleLinkRouting(_ sender: NSSwitch) {
        guard app.linkRoutingController.controlState().canChange else {
            refreshWebRoutingState()
            return
        }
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
        } ?? "Your previous default browser is the preferred one.")
    }

    @objc private func toggleAssignedBrowserFallback(_ sender: NSSwitch) {
        let enabled = sender.state == .on
        app.settingsService.setLinkRoutingUseAnyAssignedBrowserFallback(enabled)
        app.saveSettings()
        refreshCollectionOverrides()
        app.setStatus(enabled
            ? "Another browser of the collection opens links if the preferred one is missing."
            : "Links always open in the preferred browser.")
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
            } ?? "Links for \(collectionName) open in one of its browsers.")
        } catch {
            app.setStatus("Could not update the collection browser.", isError: true)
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
        if (collectionApps[AppCoordinator.switcherQuickAccessKey] ?? []).contains(where: { $0.id == browser.id }) {
            return "\(browser.name) - Quick Access"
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
