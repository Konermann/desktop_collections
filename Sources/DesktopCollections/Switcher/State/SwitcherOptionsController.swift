import AppKit
import Foundation

final class SwitcherOptionsController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    var isAutoHighlightEnabled: Bool {
        app.settings.switcherAutoHighlight ?? false
    }

    var shouldApplyCollectionWhileBrowsing: Bool {
        app.settings.switcherApplyCollectionWhileBrowsing ?? false
    }

    var currentEverywhereAppsDisplayMode: SwitcherEverywhereAppsDisplayMode {
        if let mode = app.settings.switcherEverywhereAppsDisplayMode {
            return mode
        }

        return (app.settings.switcherHideEveryCollectionAppsInViewer ?? true) ?
            .hidden :
            .mergedIntoCollections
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

    @objc func toggleAutoHighlight(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.autoHighlightSwitch?.state != .on
        app.settingsService.setSwitcherAutoHighlight(isEnabled)
        app.saveSettings()
        if !isEnabled {
            app.switcherCoordinator.previewedApplication = nil
        }
        app.setStatus(isEnabled ? "Auto highlight enabled." : "Auto highlight disabled.")
    }

    @objc func toggleApplyCollectionWhileBrowsing(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch?.state != .on
        app.settingsService.setSwitcherApplyCollectionWhileBrowsing(isEnabled)
        app.saveSettings()
        app.setStatus(isEnabled ? "Switcher Up/Down applies collections immediately." : "Switcher Up/Down only selects collections.")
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
        app.setStatus(isEnabled ? "Running apps without visible windows will be reopened." : "Running apps without visible windows will only be activated.")
    }

    @objc func toggleAdaptiveAppSizing(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.adaptiveAppSizingSwitch?.state == .on
        app.settingsService.setSwitcherAdaptiveAppSizing(isEnabled)
        app.saveSettings()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        refreshAdaptiveAppSizingControl()
        app.setStatus(isEnabled ? "Adaptive app sizing enabled." : "Adaptive app sizing disabled.")
    }

    func setUsageIconSizeRange(_ range: SwitcherIconSizeRange, persist: Bool) {
        app.settingsService.setSwitcherUsageIconSizeRange(range)
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        if persist {
            app.saveSettings()
            let normalizedRange = range.normalized(for: .usage)
            app.setStatus(String(
                format: "Usage icon sizing set to %.2fx through %.2fx.",
                normalizedRange.minimum,
                normalizedRange.maximum
            ))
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
            app.setStatus(String(
                format: "Fit-to-space icon sizing set to %.2fx through %.2fx.",
                normalizedRange.minimum,
                normalizedRange.maximum
            ))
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
            "Switcher icons now fit the available space." :
            "Switcher icons now use their fixed base size.")
    }

    @objc func toggleQuickAccessDuplicateConnections(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch?.state == .on
        app.settingsService.setSwitcherConnectQuickAccessDuplicates(isEnabled)
        app.saveSettings()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        app.setStatus(isEnabled ? "Quick Access connections enabled." : "Quick Access connections disabled.")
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
            "Switcher search now includes every collection." :
            "Switcher search now stays in the selected collection and Quick Access.")
    }

    func refreshAutoHighlightControl() {
        guard app.settingsUI.appSwitcher.autoHighlightSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.autoHighlightSwitch.state = isAutoHighlightEnabled ? .off : .on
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
        addPreferenceSection("Navigation & Selection", to: stack)
        addSearchScopeSetting(to: stack)
        addAutoHighlightSetting(to: stack)
        addCollectionBrowsingSetting(to: stack)

        addPreferenceSection("Icon Sizing", to: stack)
        addFitIconSizesSetting(to: stack)
        addAdaptiveSizingSetting(to: stack)
        addUsageIconSizeRangeSetting(to: stack)

        addPreferenceSection("Quick Access", to: stack)
        addQuickAccessModeSetting(to: stack)
        addQuickAccessConnectionSetting(to: stack)

        addPreferenceSection("App Launching", to: stack)
        addReopenSetting(to: stack)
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
            toolTip: "On by default. Search every collection while typing in Option+Tab. Current-collection and Quick Access matches remain preferred."
        ))
    }

    private func addAutoHighlightSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.autoHighlightSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleAutoHighlight(_:))
        )
        refreshAutoHighlightControl()
        stack.addArrangedSubview(switchRow(
            "Highlight Apps Only After Selection",
            switchControl: app.settingsUI.appSwitcher.autoHighlightSwitch,
            toolTip: "On by default. Turn this off to preview apps automatically while moving through Option+Tab."
        ))
    }

    private func addCollectionBrowsingSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleApplyCollectionWhileBrowsing(_:))
        )
        refreshCollectionBrowsingControl()
        stack.addArrangedSubview(switchRow(
            "Change Collections Only After App Selection",
            switchControl: app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch,
            toolTip: "On by default. Turn this off to switch desktops immediately while browsing collections with Up and Down."
        ))
    }

    private func addFitIconSizesSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.fitIconSizesToAvailableSpaceSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleFitIconSizesToAvailableSpace(_:))
        )
        refreshFitIconSizesToAvailableSpaceControl()
        stack.addArrangedSubview(switchRow(
            "Resize Icons to Fit Available Space",
            switchControl: app.settingsUI.appSwitcher.fitIconSizesToAvailableSpaceSwitch,
            toolTip: "On by default. Grow the selected collection's icons when space is available, while preserving the number of icons that fit on each row."
        ))
    }

    private func addAdaptiveSizingSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.adaptiveAppSizingSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleAdaptiveAppSizing(_:))
        )
        refreshAdaptiveAppSizingControl()
        stack.addArrangedSubview(switchRow(
            "Adapt App Icon Size to Usage",
            switchControl: app.settingsUI.appSwitcher.adaptiveAppSizingSwitch,
            toolTip: "On by default. Frequently used app icons grow and less-used icons shrink within the selected range."
        ))
    }

    private func addUsageIconSizeRangeSetting(to stack: NSStackView) {
        let rangeView = SwitcherIconSizingSettingsView(
            usageRange: usageIconSizeRange,
            fitToSpaceRange: fitToSpaceIconSizeRange
        )
        app.settingsUI.appSwitcher.iconSizingSettingsView = rangeView
        rangeView.onUsageRangeChanged = { [weak self] range, isFinal in
            self?.setUsageIconSizeRange(range, persist: isFinal)
        }
        rangeView.onFitToSpaceRangeChanged = { [weak self] range, isFinal in
            self?.setFitToSpaceIconSizeRange(range, persist: isFinal)
        }
        rangeView.setUsageControlsEnabled(isAdaptiveSizingEnabled)
        rangeView.setFitToSpaceControlsEnabled(shouldFitIconSizesToAvailableSpace)
        stack.addArrangedSubview(rangeView)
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
        popup.toolTip = "Choose whether Quick Access is hidden, merged into collections, or shown as a separate row."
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
            "Connect Quick Access Window Copies",
            switchControl: app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch,
            toolTip: "On by default. Draw a blue line between matching Quick Access and current-collection windows."
        ))
    }

    private func addReopenSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleReopenRunningAppsWithoutWindows(_:))
        )
        refreshReopenWithoutWindowsControl()
        stack.addArrangedSubview(switchRow(
            "Reopen Running Apps Without Visible Windows",
            switchControl: app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch,
            toolTip: "On by default. Selecting a running app without a visible normal window sends a reopen request."
        ))
    }
}
