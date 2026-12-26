import AppKit
import Foundation

final class SwitcherOptionsController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    var shouldApplyCollectionWhileBrowsing: Bool {
        app.settings.switcherApplyCollectionWhileBrowsing ?? false
    }

    var currentEverywhereAppsDisplayMode: SwitcherEverywhereAppsDisplayMode {
        app.settings.switcherEverywhereAppsDisplayMode ?? .hidden
    }

    var shouldReopenRunningAppsWithoutWindows: Bool {
        app.settings.switcherReopenRunningAppsWithoutWindows ?? true
    }

    var isAdaptiveSizingEnabled: Bool {
        app.settings.switcherAdaptiveAppSizing ?? true
    }

    var shouldFitIconSizesToAvailableSpace: Bool {
        app.settings.switcherFitIconSizesToAvailableSpace ?? true
    }

    var usageIconSizeRange: SwitcherIconSizeRange {
        (app.settings.switcherUsageIconSizeRange ?? .defaultUsage).normalized(for: .usage)
    }

    var fitToSpaceIconSizeRange: SwitcherIconSizeRange {
        (app.settings.switcherFitToSpaceIconSizeRange ?? .defaultFitToSpace)
            .normalized(for: .fitToSpace)
    }

    var shouldConnectQuickAccessDuplicates: Bool {
        app.settings.switcherConnectQuickAccessDuplicates ?? true
    }

    var shouldSearchAllCollections: Bool {
        app.settings.switcherSearchAllCollections ?? true
    }

    @objc func toggleApplyCollectionWhileBrowsing(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch?.state != .on
        app.settingsService.setSwitcherApplyCollectionWhileBrowsing(isEnabled)
        app.saveSettings()
        app.setStatus(isEnabled
            ? "Your desktops change as soon as you go up or down in the switcher."
            : "Your desktops change when you choose an app.")
    }

    @objc func changeEverywhereAppsDisplayMode(_ sender: Any?) {
        let rawValue = app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup?.selectedItem?.representedObject as? String
        let mode = rawValue.flatMap(SwitcherEverywhereAppsDisplayMode.init(rawValue:)) ?? .hidden
        app.settingsService.setSwitcherEverywhereAppsDisplayMode(mode)
        app.saveSettings()
        app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange()
        app.setStatus(mode.statusText)
    }

    @objc func toggleReopenRunningAppsWithoutWindows(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch?.state == .on
        app.settingsService.setSwitcherReopenRunningAppsWithoutWindows(isEnabled)
        app.saveSettings()
        app.setStatus(isEnabled ? "Apps without a window open a new one." : "Apps without a window show only their menu bar.")
    }

    @objc func toggleAdaptiveAppSizing(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.adaptiveAppSizingSwitch?.state == .on
        app.settingsService.setSwitcherAdaptiveAppSizing(isEnabled)
        app.saveSettings()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        refreshAdaptiveAppSizingControl()
        app.setStatus(isEnabled ? "Apps that you use often get larger icons." : "All apps get equally large icons.")
    }

    func setUsageIconSizeRange(_ range: SwitcherIconSizeRange, persist: Bool) {
        app.settingsService.setSwitcherUsageIconSizeRange(range)
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        if persist {
            app.saveSettings()
            let normalizedRange = range.normalized(for: .usage)
            app.setStatus("Icons get \(normalizedRange.text) of their size, depending on use.")
        }
    }

    func setFitToSpaceIconSizeRange(_ range: SwitcherIconSizeRange, persist: Bool) {
        app.settingsService.setSwitcherFitToSpaceIconSizeRange(range)
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        if persist {
            app.saveSettings()
            let normalizedRange = range.normalized(for: .fitToSpace)
            app.setStatus("Icons get \(normalizedRange.text) of their size, depending on the space.")
        }
    }

    @objc func toggleFitIconSizesToAvailableSpace(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.fitIconSizesToAvailableSpaceSwitch?.state == .on
        app.settingsService.setSwitcherFitIconSizesToAvailableSpace(isEnabled)
        app.saveSettings()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        refreshFitIconSizesToAvailableSpaceControl()
        app.setStatus(isEnabled ?
            "Icons fit the available space." :
            "Icons always have the same size.")
    }

    @objc func toggleQuickAccessDuplicateConnections(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch?.state == .on
        app.settingsService.setSwitcherConnectQuickAccessDuplicates(isEnabled)
        app.saveSettings()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        app.setStatus(isEnabled ? "Lines connect the same app." : "Lines are off.")
    }

    @objc func toggleSearchAllCollections(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.searchAllCollectionsSwitch?.state == .on
        app.settingsService.setSwitcherSearchAllCollections(isEnabled)
        app.saveSettings()
        if app.switcherCoordinator.searchController.isActive {
            app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
            app.switcherCoordinator.renderingController.renderSwitcherItems()
            app.switcherCoordinator.renderingController.showSwitcherPanel()
        }
        app.setStatus(isEnabled ?
            "Typing finds the apps of all collections." :
            "Typing finds only apps of this collection and Quick Access.")
    }

    func refreshCollectionBrowsingControl() {
        guard app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch.state =
            shouldApplyCollectionWhileBrowsing ? .off : .on
    }

    func refreshViewerSharedAppsControl() {
        guard app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup != nil else {
            return
        }
        let mode = currentEverywhereAppsDisplayMode
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup.selectItem(withTitle: mode.title)
    }

    func refreshReopenWithoutWindowsControl() {
        guard app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch.state =
            shouldReopenRunningAppsWithoutWindows ? .on : .off
    }

    func refreshQuickAccessDuplicateConnectionsControl() {
        guard app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch.state =
            shouldConnectQuickAccessDuplicates ? .on : .off
    }

    func refreshAdaptiveAppSizingControl() {
        if app.settingsUI.appSwitcher.adaptiveAppSizingSwitch != nil {
            app.settingsUI.appSwitcher.adaptiveAppSizingSwitch.state =
                isAdaptiveSizingEnabled ? .on : .off
        }
        app.settingsUI.appSwitcher.iconSizingSettingsView?
            .setUsageControlsEnabled(isAdaptiveSizingEnabled)
    }

    func refreshIconSizeRangeControls() {
        app.settingsUI.appSwitcher.iconSizingSettingsView?.setUsageRange(usageIconSizeRange)
        app.settingsUI.appSwitcher.iconSizingSettingsView?
            .setFitToSpaceRange(fitToSpaceIconSizeRange)
    }

    func refreshFitIconSizesToAvailableSpaceControl() {
        guard app.settingsUI.appSwitcher.fitIconSizesToAvailableSpaceSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.fitIconSizesToAvailableSpaceSwitch.state =
            shouldFitIconSizesToAvailableSpace ? .on : .off
        app.settingsUI.appSwitcher.iconSizingSettingsView?
            .setFitToSpaceControlsEnabled(shouldFitIconSizesToAvailableSpace)
    }

    func refreshSearchAllCollectionsControl() {
        guard app.settingsUI.appSwitcher.searchAllCollectionsSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.searchAllCollectionsSwitch.state =
            shouldSearchAllCollections ? .on : .off
    }

    @objc func refreshBlocklistOptions(_ sender: Any?) {
        app.switcherCoordinator.appIdentityCacheController.clearSwitcherAppIdentityCaches()
        app.switcherCoordinator.assignmentControlsController.refreshAppSwitcherControls(forceDiscovery: true)
        app.setStatus("Switcher app list refreshed.")
    }

    @objc func refreshAssignmentOptions(_ sender: Any?) {
        app.switcherCoordinator.appIdentityCacheController.clearSwitcherAppIdentityCaches()
        app.switcherCoordinator.assignmentControlsController.refreshAppSwitcherControls(forceDiscovery: true)
        app.setStatus("Switcher assignment app list refreshed.")
    }

    func addGeneralSettings(to stack: NSStackView) {
        addSearchScopeSetting(to: stack)
        addCollectionBrowsingSetting(to: stack)
        addReopenSetting(to: stack)

        addPreferenceSection("Icon Size", to: stack)
        addIconSizeSettings(to: stack)

        addPreferenceSection("Quick Access", to: stack)
        addQuickAccessModeSetting(to: stack)
        addQuickAccessConnectionSetting(to: stack)
    }

    private func addPreferenceSection(_ title: String, to stack: NSStackView) {
        if let previousView = stack.arrangedSubviews.last {
            stack.setCustomSpacing(16, after: previousView)
        }
        let row = horizontalRow()
        row.spacing = 10
        let label = copyableLabel(title)
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        let divider = NSBox()
        divider.boxType = .separator
        divider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        divider.widthAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true
        row.addArrangedSubview(label)
        row.addArrangedSubview(divider)
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.setCustomSpacing(6, after: row)
    }

    private func addSearchScopeSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.searchAllCollectionsSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleSearchAllCollections(_:))
        )
        refreshSearchAllCollectionsControl()
        stack.addArrangedSubview(switchRow(
            "Search All Collections",
            switchControl: app.settingsUI.appSwitcher.searchAllCollectionsSwitch,
            toolTip: "On by default. Typing also finds apps of the other collections. Apps of this collection come first."
        ))
    }

    private func addCollectionBrowsingSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleApplyCollectionWhileBrowsing(_:))
        )
        refreshCollectionBrowsingControl()
        stack.addArrangedSubview(switchRow(
            "Stay on This Desktop Until You Choose an App",
            switchControl: app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch,
            toolTip: "On by default. Otherwise your desktops change as soon as you go up or down in the switcher."
        ))
    }

    private func addIconSizeSettings(to stack: NSStackView) {
        let controls = app.settingsUI.appSwitcher
        controls.fitIconSizesToAvailableSpaceSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleFitIconSizesToAvailableSpace(_:))
        )
        controls.adaptiveAppSizingSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleAdaptiveAppSizing(_:))
        )
        let sizing = SwitcherIconSizingSettingsView(
            fitToSpaceSwitch: switchRow(
                "Fit Icons to the Available Space",
                switchControl: controls.fitIconSizesToAvailableSpaceSwitch,
                toolTip: "On by default. Icons get larger if a collection has only a few apps."
            ),
            fitToSpaceRange: fitToSpaceIconSizeRange,
            usageSwitch: switchRow(
                "Larger Icons for Apps You Use Often",
                switchControl: controls.adaptiveAppSizingSwitch,
                toolTip: "On by default. Apps that you rarely use get smaller icons."
            ),
            usageRange: usageIconSizeRange
        )
        sizing.onUsageRangeChanged = { [weak self] range, isFinal in
            self?.setUsageIconSizeRange(range, persist: isFinal)
        }
        sizing.onFitToSpaceRangeChanged = { [weak self] range, isFinal in
            self?.setFitToSpaceIconSizeRange(range, persist: isFinal)
        }
        controls.iconSizingSettingsView = sizing
        refreshFitIconSizesToAvailableSpaceControl()
        refreshAdaptiveAppSizingControl()
        sizing.sizes = { [unowned self] in iconSizePreview(on: $0) }
        stack.addArrangedSubview(sizing)
    }

    /// Prepares and measures the switcher like a real opening, so the sizes are the real ones.
    private func iconSizePreview(on screen: NSScreen?) -> SwitcherIconSizePreview {
        let switcher = app.switcherCoordinator
        if switcher.renderer.panel?.isVisible != true {
            switcher.prepareRows()
        }
        let row = switcher.renderingController.selectedSwitcherRow()
        return SwitcherIconSizePreview(
            appearance: switcher.renderingController.switcherLayoutMetrics(for: screen).currentAppearance,
            usageRange: isAdaptiveSizingEnabled ? usageIconSizeRange : nil,
            place: shouldFitIconSizesToAvailableSpace ? row.map { row in
                let apps = row.items.count == 1 ? "1 app" : "\(row.items.count) apps"
                return "\(row.configuration.name) with \(apps) on this display"
            } : nil
        )
    }

    private func addQuickAccessModeSetting(to stack: NSStackView) {
        let row = horizontalRow()
        let label = copyableLabel("Quick Access Apps")
        label.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup = popup
        popup.widthAnchor.constraint(equalToConstant: 230).isActive = true
        for mode in SwitcherEverywhereAppsDisplayMode.allCases {
            popup.addItem(withTitle: mode.title)
            popup.lastItem?.representedObject = mode.rawValue
        }
        popup.target = self
        popup.action = #selector(changeEverywhereAppsDisplayMode(_:))
        refreshViewerSharedAppsControl()
        popup.toolTip = "Quick Access holds the apps that you need in every collection."
        row.addArrangedSubview(label)
        row.addArrangedSubview(popup)
        stack.addArrangedSubview(row)
    }

    private func addQuickAccessConnectionSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleQuickAccessDuplicateConnections(_:))
        )
        refreshQuickAccessDuplicateConnectionsControl()
        stack.addArrangedSubview(switchRow(
            "Connect the Same App With a Line",
            switchControl: app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch,
            toolTip: "On by default. The line leads from the app in Quick Access to its window in this collection."
        ))
    }

    private func addReopenSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleReopenRunningAppsWithoutWindows(_:))
        )
        refreshReopenWithoutWindowsControl()
        stack.addArrangedSubview(switchRow(
            "Open a Window If an App Has None",
            switchControl: app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch,
            toolTip: "On by default. Otherwise choosing a running app without a window shows only its menu bar."
        ))
    }
}
