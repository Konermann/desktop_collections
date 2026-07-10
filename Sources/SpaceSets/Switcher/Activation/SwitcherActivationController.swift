import AppKit
import Foundation

final class SwitcherActivationController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func showOrAdvanceWindowSwitcher() {
        app.switcherCoordinator.prepareForRuntime()
        let profiler = SpaceSetsProfiler(
            "WindowSwitcher.open",
            metadata: "alreadyVisible=\(app.switcherCoordinator.panel?.isVisible == true)"
        )
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        if app.switcherCoordinator.panel?.isVisible == true {
            profiler.measure("advance_selection") {
                app.switcherCoordinator.inputSelectionController.selectSwitcherItem(offset: 1)
            }
            profileResult = "result=advanced"
            return
        }

        profiler.measure("capture_previous_application") {
            app.switcherCoordinator.stateController.captureSwitcherPreviousApplication()
        }
        profiler.measure("reset_preview_restore_state") {
            app.switcherCoordinator.appOrderSnapshot.removeAll()
            app.switcherCoordinator.didPreviewApplication = false
        }
        if app.switcherCoordinator.optionsController.isAutoHighlightEnabled {
            profiler.measure("capture_app_order_snapshot") {
                app.switcherCoordinator.stateController.captureSwitcherAppOrderSnapshot()
            }
        }
        profiler.measure("reset_switcher_state") {
            app.switcherCoordinator.selectedIndexByCollectionID.removeAll()
            app.switcherCoordinator.searchController.resetSwitcherSearch()
        }
        let model = profiler.measure("load_collection_rows") {
            app.switcherCoordinator.discoveryController.availableSwitcherCollectionModel()
        }
        app.switcherCoordinator.replaceCollectionModel(model)
        let rowCount = app.switcherCoordinator.rows.count
        let appCount = app.switcherCoordinator.rows.reduce(0) { $0 + $1.items.count }
        guard app.switcherCoordinator.rows.contains(where: { !$0.items.isEmpty }) ||
                !app.switcherCoordinator.session.everywhereItems.isEmpty else {
            app.switcherCoordinator.previousApplication = nil
            app.switcherCoordinator.appOrderSnapshot.removeAll()
            app.switcherCoordinator.didPreviewApplication = false
            app.setStatus("No unblocked or launchable apps are available for the switcher.", isError: true)
            profileResult = "result=no_apps rows=\(rowCount) apps=\(appCount)"
            return
        }

        profiler.measure("select_initial_items", metadata: "rows=\(rowCount) apps=\(appCount)") {
            app.switcherCoordinator.selectedCollectionIndex = app.switcherCoordinator.renderingController.selectedConfigurationSwitcherRowIndex()
            app.switcherCoordinator.selectedIndex = 0
            app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
            app.switcherCoordinator.lastMouseMovementTime = 0
            app.switcherCoordinator.returnCollectionIndexBeforeEverywhere = nil
            app.switcherCoordinator.inputSelectionController.resetSwitcherModifierStateFromCurrentFlags()
        }
        profiler.measure("build_panel_if_needed") {
            app.switcherCoordinator.renderingController.buildSwitcherPanelIfNeeded()
        }
        profiler.measure("render_items") {
            app.switcherCoordinator.shouldDeferMissingPlacementStatus = true
            app.switcherCoordinator.renderingController.renderSwitcherItems()
            app.switcherCoordinator.shouldDeferMissingPlacementStatus = false
        }
        profiler.measure("show_panel") {
            app.switcherCoordinator.renderingController.showSwitcherPanel()
        }
        profiler.measure("install_input_monitors") {
            app.switcherCoordinator.inputSelectionController.installSwitcherKeyMonitor()
        }
        app.switcherCoordinator.placementController.scheduleSwitcherPlacementStatusRefresh()
        profiler.measure("preview_selected_item") {
            app.switcherCoordinator.inputSelectionController.previewSelectedSwitcherItem()
        }
        profileResult = "result=shown rows=\(rowCount) apps=\(appCount) selectedCollectionIndex=\(app.switcherCoordinator.selectedCollectionIndex) selectedItemIndex=\(app.switcherCoordinator.selectedIndex)"
    }

    func refocusSwitcherPanel() {
        guard let panel = app.switcherCoordinator.panel,
              panel.isVisible else {
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.contentView)
    }

    func activateSelectedSwitcherItem() {
        guard app.switcherCoordinator.items.indices.contains(app.switcherCoordinator.selectedIndex) else {
            hideWindowSwitcher(restoreFocus: true)
            return
        }

        activateSwitcherItem(at: app.switcherCoordinator.selectedIndex)
    }

    func activateSwitcherItem(at index: Int) {
        guard app.switcherCoordinator.items.indices.contains(index) else {
            hideWindowSwitcher(restoreFocus: true)
            return
        }

        app.switcherCoordinator.selectedIndex = index
        let item = app.switcherCoordinator.items[app.switcherCoordinator.selectedIndex]
        let collectionIndex = app.switcherCoordinator.selectedCollectionIndex
        let targetApplication = switcherRunningApplication(for: item)
        let finderCollectionIndex = targetApplication.flatMap {
            finderCollectionIndexIfNewWindowIsNeeded(for: $0, selectedCollectionIndex: collectionIndex)
        }
        hideWindowSwitcher(restoreFocus: false)

        if let targetApplication,
           let finderCollectionIndex {
            openFinderWindow(
                for: targetApplication,
                item: item,
                collectionIndex: finderCollectionIndex
            )
            return
        }

        if targetApplication != nil {
            if activateSwitcherItem(item, updateStatusOnFailure: true) {
                markSwitcherItemUsed(item)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self, targetApplication] in
                    _ = self?.applySwitcherCollectionIfNeeded(
                        at: collectionIndex,
                        targetApplication: targetApplication,
                        force: true
                    )
                }
            }
            return
        }

        let didApplyCollection = applySwitcherCollectionIfNeeded(
            at: collectionIndex,
            targetApplication: nil,
            force: true
        )
        let activate = { [weak self, item] in
            guard let self else {
                return
            }
            if self.activateSwitcherItem(item, updateStatusOnFailure: true) {
                self.markSwitcherItemUsed(item)
            }
        }
        if didApplyCollection {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: activate)
        } else {
            activate()
        }
    }

    private func finderCollectionIndexIfNewWindowIsNeeded(
        for application: NSRunningApplication,
        selectedCollectionIndex: Int
    ) -> Int? {
        guard application.bundleIdentifier == "com.apple.finder",
              let collectionIndex = effectiveCollectionIndex(at: selectedCollectionIndex),
              app.switcherCoordinator.rows.indices.contains(collectionIndex) else {
            return nil
        }

        let configuration = app.switcherCoordinator.rows[collectionIndex].configuration
        let presence = app.switcherCoordinator.placementController.switcherWindowPresence(
            for: application,
            in: configuration
        )
        spacesetsDebugLog(
            "Finder collection window presence=\(String(describing: presence)) collection=\(configuration.name)",
            category: "Switcher"
        )
        return presence == .absent ? collectionIndex : nil
    }

    private func effectiveCollectionIndex(at selectedIndex: Int) -> Int? {
        guard app.switcherCoordinator.rows.indices.contains(selectedIndex) else {
            return nil
        }

        let selectedRow = app.switcherCoordinator.rows[selectedIndex]
        guard selectedRow.isEverywhereRow else {
            return selectedIndex
        }

        return app.switcherCoordinator.rows.firstIndex { row in
            !row.isEverywhereRow && row.configuration.id == app.settings.selectedConfigurationID
        }
    }

    private func openFinderWindow(
        for application: NSRunningApplication,
        item: SwitcherItem,
        collectionIndex: Int
    ) {
        let didApplyCollection = applySwitcherCollectionIfNeeded(
            at: collectionIndex,
            targetApplication: nil,
            force: true
        )
        let reopen = { [weak self, application, item] in
            guard let self else {
                return
            }

            if self.app.switcherCoordinator.activationService.reopenApplication(application) {
                self.markApplicationUsed(application)
                self.markSwitcherItemUsed(item)
                spacesetsDebugLog("opened Finder window in selected collection", category: "Switcher")
            } else {
                _ = self.activateRunningSwitcherApplication(
                    application,
                    item: item,
                    updateStatusOnFailure: true
                )
            }
        }

        if didApplyCollection {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: reopen)
        } else {
            reopen()
        }
    }

    func applySwitcherCollectionIfNeeded(
        at index: Int,
        targetApplication: NSRunningApplication? = nil,
        force: Bool = false
    ) -> Bool {
        guard app.switcherCoordinator.rows.indices.contains(index) else {
            return false
        }

        let row = app.switcherCoordinator.rows[index]
        guard !row.isEverywhereRow else {
            return false
        }
        guard app.settings.configurations.indices.contains(row.configurationIndex) else {
            return false
        }

        let configuration = app.settings.configurations[row.configurationIndex]
        let isAlreadySelected = app.settings.selectedConfigurationID == configuration.id
        guard force || !isAlreadySelected else {
            return false
        }

        if !isAlreadySelected {
            try? app.settingsService.selectConfiguration(id: configuration.id)
            app.saveSettings()
            app.collectionsController.refreshAll()
        }

        let excludedDisplayIDs = targetApplication.map {
            displayIDsAlreadyHandledBySwitcherActivation(for: $0)
        } ?? []
        if !excludedDisplayIDs.isEmpty {
            spacesetsDebugLog(
                "partial collection apply collection=\(configuration.name) skippedDisplays=\(excludedDisplayIDs.sorted().joined(separator: ",")) targetPID=\(targetApplication?.processIdentifier ?? 0)",
                category: "Switcher"
            )
        }

        app.collectionActionsController.apply(
            configuration: configuration,
            excludingDisplayIDs: excludedDisplayIDs
        )
        return app.displays.contains { !excludedDisplayIDs.contains($0.id) }
    }

    private func displayIDsAlreadyHandledBySwitcherActivation(
        for application: NSRunningApplication
    ) -> Set<String> {
        guard let displayID = app.switcherCoordinator.placementController
            .preferredDisplayIDForActivatedSwitcherWindow(for: application) else {
            let allDisplayIDs = app.switcherCoordinator.placementController
                .displayIDsContainingSwitcherWindows(for: application)
            spacesetsDebugLog(
                "partial collection apply has no focused display for targetPID=\(application.processIdentifier) appDisplayIDs=\(allDisplayIDs.sorted().joined(separator: ",")); applying all displays",
                category: "Switcher"
            )
            return []
        }

        return [displayID]
    }

    @discardableResult
    func activateSwitcherItem(_ item: SwitcherItem, updateStatusOnFailure: Bool = false) -> Bool {
        if let application = switcherRunningApplication(for: item) {
            if item.application == nil || item.application?.isTerminated == true {
                spacesetsDebugLog(
                    "resolved not-running switcher item to running app name=\(item.name) id=\(item.id) pid=\(application.processIdentifier)",
                    category: "Switcher"
                )
            }
            return activateRunningSwitcherApplication(
                application,
                item: item,
                updateStatusOnFailure: updateStatusOnFailure
            )
        }

        return openSwitcherItem(item, updateStatusOnFailure: updateStatusOnFailure)
    }

    func switcherRunningApplication(for item: SwitcherItem) -> NSRunningApplication? {
        if let application = item.application,
           !application.isTerminated {
            return application
        }

        let runningRecords = app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        return app.switcherCoordinator.appIdentityLookupController.switcherRunningApplication(
            for: item,
            runningRecords: runningRecords
        )
    }

    @discardableResult
    func activateRunningSwitcherApplication(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        updateStatusOnFailure: Bool = false
    ) -> Bool {
        if app.switcherCoordinator.optionsController.shouldReopenRunningAppsWithoutWindows,
           !switcherApplicationHasVisibleNormalWindow(application) {
            spacesetsDebugLog(
                "reopening running app without visible windows name=\(item.name) pid=\(application.processIdentifier)",
                category: "Switcher"
            )
            _ = app.switcherCoordinator.activationService.reopenApplication(application)
        }

        return activateApplicationForSwitcher(application, updateStatusOnFailure: updateStatusOnFailure)
    }

    @discardableResult
    func openSwitcherItem(_ item: SwitcherItem, updateStatusOnFailure: Bool = false) -> Bool {
        guard let launchURL = item.launchURL else {
            if updateStatusOnFailure {
                app.setStatus("Could not find \(item.name) to launch.", isError: true)
            }
            return false
        }

        if launchURL.pathExtension == "app" {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.createsNewApplicationInstance = false
            NSWorkspace.shared.openApplication(at: launchURL, configuration: configuration) { [weak self, item] application, error in
                DispatchQueue.main.async {
                    if let application {
                        self?.markApplicationUsed(application)
                        self?.markSwitcherItemUsed(item)
                    } else if let error {
                        self?.app.setStatus("Could not launch \(item.name): \(error.localizedDescription)", isError: true)
                    }
                }
            }
            return true
        }

        let opened = NSWorkspace.shared.open(launchURL)
        if !opened && updateStatusOnFailure {
            app.setStatus("Could not launch \(item.name).", isError: true)
        }
        return opened
    }

    func switcherApplicationHasVisibleNormalWindow(_ application: NSRunningApplication) -> Bool {
        app.switcherCoordinator.activationService.applicationHasVisibleNormalWindow(application)
    }

    @discardableResult
    func activateApplicationForSwitcher(
        _ application: NSRunningApplication,
        updateStatusOnFailure: Bool = false
    ) -> Bool {
        if application.isHidden {
            _ = application.unhide()
        }
        let activated = application.activate(options: [.activateAllWindows])
        if !activated && updateStatusOnFailure {
            app.setStatus(
                "Could not activate \(app.switcherCoordinator.appIdentityLookupController.switcherAppName(for: application)).",
                isError: true
            )
        }
        return activated
    }

    func markApplicationUsed(_ application: NSRunningApplication) {
        guard let key = app.switcherCoordinator.stateController.usageKey(for: application) else {
            return
        }
        app.switcherCoordinator.appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
    }

    func markSwitcherItemUsed(_ item: SwitcherItem) {
        if let application = item.application {
            markApplicationUsed(application)
        }

        guard let key = app.switcherCoordinator.stateController.usageKey(for: item) else {
            return
        }
        app.switcherCoordinator.appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
    }

    func hideWindowSwitcher(restoreFocus: Bool = true) {
        app.switcherCoordinator.panel?.orderOut(nil)
        app.switcherCoordinator.isPreviewActivation = false
        app.switcherCoordinator.previewedApplication = nil
        app.switcherCoordinator.session.inputController.removeMonitors()

        if restoreFocus {
            if app.switcherCoordinator.didPreviewApplication {
                app.switcherCoordinator.stateController.restoreSwitcherAppOrderSnapshot()
            }
            if let switcherPreviousApplication = app.switcherCoordinator.previousApplication,
               !switcherPreviousApplication.isTerminated {
                switcherPreviousApplication.activate(options: [])
            }
        }

        app.switcherCoordinator.previousApplication = nil
        app.switcherCoordinator.appOrderSnapshot.removeAll()
        app.switcherCoordinator.didPreviewApplication = false
        app.switcherCoordinator.returnCollectionIndexBeforeEverywhere = nil
        app.switcherCoordinator.session.modifierStateMachine.reset()
        app.switcherCoordinator.searchController.resetSwitcherSearch()
    }
}
