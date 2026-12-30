import AppKit

/// Reads and changes how the switcher looks and behaves.
final class SwitcherOptionsController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    // MARK: Reading

    func isOn(_ option: SwitcherOption) -> Bool {
        option.isOn(in: app.settings)
    }

    var shouldApplyCollectionWhileBrowsing: Bool {
        !isOn(.staysOnDesktop)
    }

    var shouldReopenRunningAppsWithoutWindows: Bool {
        isOn(.opensMissingWindow)
    }

    var isAdaptiveSizingEnabled: Bool {
        isOn(.enlargesOftenUsedApps)
    }

    var shouldFitIconSizesToAvailableSpace: Bool {
        isOn(.fitsIcons)
    }

    var shouldConnectQuickAccessDuplicates: Bool {
        isOn(.connectsSameApp)
    }

    var shouldSearchAllCollections: Bool {
        isOn(.searchesAllCollections)
    }

    var currentEverywhereAppsDisplayMode: SwitcherEverywhereAppsDisplayMode {
        app.settings.switcherEverywhereAppsDisplayMode ?? .hidden
    }

    var usageIconSizeRange: SwitcherIconSizeRange {
        (app.settings.switcherUsageIconSizeRange ?? .defaultUsage).normalized(for: .usage)
    }

    var fitToSpaceIconSizeRange: SwitcherIconSizeRange {
        (app.settings.switcherFitToSpaceIconSizeRange ?? .defaultFitToSpace)
            .normalized(for: .fitToSpace)
    }

    // MARK: Changing

    func set(_ option: SwitcherOption, isOn: Bool) {
        option.set(isOn, in: &app.settings)
        didChange("\(option.question): \(option.answer(isOn: isOn)).")
    }

    func setEverywhereAppsDisplayMode(_ mode: SwitcherEverywhereAppsDisplayMode) {
        app.settingsService.setSwitcherEverywhereAppsDisplayMode(mode)
        didChange("Quick Access: \(mode.title).")
    }

    /// - Parameter isFinal: False while somebody still drags the slider.
    func setIconSizeRange(_ range: SwitcherIconSizeRange, for purpose: SwitcherIconSizingPurpose, isFinal: Bool) {
        switch purpose {
        case .usage:
            app.settingsService.setSwitcherUsageIconSizeRange(range)
        case .fitToSpace:
            app.settingsService.setSwitcherFitToSpaceIconSizeRange(range)
        }
        if isFinal {
            didChange("Size of the icons: \(range.normalized(for: purpose).text).")
        }
    }

    private func didChange(_ message: String) {
        app.saveSettings()
        refreshVisibleSwitcher()
        app.settingsWindowCoordinator.refreshSelectedPage()
        app.logChange(message)
    }

    /// Shows changed settings in a switcher that is open.
    func refreshVisibleSwitcher(closesWithoutItems: Bool = false) {
        let switcher = app.switcherCoordinator
        guard switcher.renderer.panel?.isVisible == true else {
            return
        }

        let selectedID = switcher.renderingController.selectedSwitcherRow()?.configuration.id
        switcher.replaceCollectionModel(switcher.discoveryController.availableSwitcherCollectionModel())
        guard switcher.hasItems else {
            switcher.activationController.hideWindowSwitcher()
            return
        }

        // The row of the apps without a place is gone as soon as the last one is sorted.
        switcher.selectedCollectionIndex = switcher.rows.firstIndex { $0.configuration.id == selectedID } ??
            switcher.renderingController.selectedConfigurationSwitcherRowIndex()
        switcher.inputSelectionController.refreshSelectedSwitcherItems()
        if closesWithoutItems && switcher.items.isEmpty {
            switcher.activationController.hideWindowSwitcher()
            return
        }
        switcher.renderingController.renderSwitcherItems()
        switcher.renderingController.showSwitcherPanel()
    }
}
