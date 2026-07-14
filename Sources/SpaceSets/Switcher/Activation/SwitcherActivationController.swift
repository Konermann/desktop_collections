import AppKit
import Foundation

final class SwitcherActivationController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func showOrAdvanceWindowSwitcher() {
        app.switcherCoordinator.prepareForRuntime()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.inputSelectionController.selectSwitcherItem(offset: 1)
            return
        }

        app.switcherCoordinator.transitionController.cancel()
        app.switcherCoordinator.previousApplication =
            app.switcherCoordinator.activationService.capturePreviousApplication()
        app.switcherCoordinator.appOrderSnapshot.removeAll()
        app.switcherCoordinator.didPreviewApplication = false
        if app.switcherCoordinator.optionsController.isAutoHighlightEnabled {
            app.switcherCoordinator.appOrderSnapshot =
                app.switcherCoordinator.activationService.captureAppOrderSnapshot()
        }
        app.switcherCoordinator.selectedIndexByCollectionID.removeAll()
        app.switcherCoordinator.searchController.resetSwitcherSearch()

        let model = SpaceSetsProfiler.measure("Switcher.collectionModel", thresholdMs: 5) {
            app.switcherCoordinator.discoveryController.availableSwitcherCollectionModel()
        }
        app.switcherCoordinator.replaceCollectionModel(model)
        guard app.switcherCoordinator.rows.contains(where: { !$0.items.isEmpty }) ||
                !app.switcherCoordinator.everywhereItems.isEmpty else {
            app.switcherCoordinator.previousApplication = nil
            app.switcherCoordinator.appOrderSnapshot.removeAll()
            app.switcherCoordinator.didPreviewApplication = false
            app.setStatus("No unblocked or launchable apps are available for the switcher.", isError: true)
            return
        }

        app.switcherCoordinator.selectedCollectionIndex =
            app.switcherCoordinator.renderingController.selectedConfigurationSwitcherRowIndex()
        app.switcherCoordinator.selectedIndex = 0
        app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
        app.switcherCoordinator.lastMouseMovementTime = 0
        app.switcherCoordinator.returnCollectionIndexBeforeEverywhere = nil
        app.switcherCoordinator.inputSelectionController.resetSwitcherModifierStateFromCurrentFlags()
        app.switcherCoordinator.renderingController.buildSwitcherPanelIfNeeded()
        SpaceSetsProfiler.measure("Switcher.firstRender", thresholdMs: 5) {
            app.switcherCoordinator.shouldDeferMissingPlacementStatus = true
            app.switcherCoordinator.renderingController.renderSwitcherItems()
            app.switcherCoordinator.shouldDeferMissingPlacementStatus = false
        }
        app.switcherCoordinator.renderingController.showSwitcherPanel()
        app.switcherCoordinator.inputSelectionController.installSwitcherKeyMonitor()
        app.switcherCoordinator.placementController.scheduleSwitcherPlacementStatusRefresh()
        app.switcherCoordinator.inputSelectionController.previewSelectedSwitcherItem()
    }

    func refocusSwitcherPanel() {
        guard let panel = app.switcherCoordinator.renderer.panel,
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
        let effectiveCollectionIndex = effectiveCollectionIndex(at: collectionIndex)
        let browserPlan = effectiveCollectionIndex.flatMap { index in
            app.collectionBrowserWindowController.switcherPlan(
                for: item,
                application: targetApplication,
                configuration: app.switcherCoordinator.rows[index].configuration
            )
        }
        let finderCollectionIndex = targetApplication.flatMap {
            finderCollectionIndexIfNewWindowIsNeeded(for: $0, selectedCollectionIndex: collectionIndex)
        }
        app.switcherCoordinator.transitionController.cancel()
        hideWindowSwitcher(restoreFocus: false)

        if let browserPlan,
           let effectiveCollectionIndex {
            activateCollectionBrowser(
                browserPlan,
                item: item,
                collectionIndex: effectiveCollectionIndex
            )
            return
        }

        if let targetApplication,
           let finderCollectionIndex {
            openFinderWindow(
                for: targetApplication,
                item: item,
                collectionIndex: finderCollectionIndex
            )
            return
        }

        if let targetApplication {
            app.switcherCoordinator.transitionController.activateExistingApplication(
                targetApplication,
                item: item,
                collectionIndex: collectionIndex
            )
            return
        }

        let didApplyCollection = applySwitcherCollectionIfNeeded(
            at: collectionIndex,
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

    private func activateCollectionBrowser(
        _ plan: CollectionBrowserSwitcherPlan,
        item: SwitcherItem,
        collectionIndex: Int
    ) {
        _ = applySwitcherCollectionIfNeeded(at: collectionIndex, force: true)
        app.collectionBrowserWindowController.performSwitcherPlan(plan) { [weak self, item] succeeded in
            guard let self else {
                return
            }
            guard succeeded else {
                self.app.setStatus(
                    "Could not open \(plan.browser.reference.name) for \(plan.configuration.name).",
                    isError: true
                )
                return
            }
            if let application = plan.application {
                self.markApplicationUsed(application)
            }
            self.markSwitcherItemUsed(item)
            let verb = plan.action == .reuseWindow ? "Focused" : "Opened"
            self.app.setStatus(
                "\(verb) \(plan.browser.reference.name) for \(plan.configuration.name)."
            )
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
            force: true
        )
        let openFolder = { [weak self, application, item] in
            guard let self else {
                return
            }

            let homeDirectory = FileManager.default.homeDirectoryForCurrentUser
            if NSWorkspace.shared.open(homeDirectory) {
                self.markApplicationUsed(application)
                self.markSwitcherItemUsed(item)
                spacesetsDebugLog(
                    "requested Finder window for home directory in selected collection",
                    category: "Switcher"
                )
            } else {
                _ = self.activateRunningSwitcherApplication(
                    application,
                    item: item,
                    updateStatusOnFailure: true
                )
            }
        }

        if didApplyCollection {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: openFolder)
        } else {
            openFolder()
        }
    }

    func applySwitcherCollectionIfNeeded(
        at index: Int,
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

        app.collectionActionsController.apply(configuration: configuration)
        return !app.displays.isEmpty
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
            let identityQuery = app.switcherCoordinator.appIdentityLookupController.switcherIdentityQuery(
                forStoredID: item.id
            )
            configuration.activates = true
            configuration.createsNewApplicationInstance = identityQuery.requiresExactApplicationInstance
            spacesetsDebugLog(
                "launching app name=\(item.name) path=\(launchURL.path) exactInstance=\(configuration.createsNewApplicationInstance)",
                category: "Switcher"
            )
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
        let activated = application.activate(options: [])
        if !activated && updateStatusOnFailure {
            app.setStatus(
                "Could not activate \(app.switcherCoordinator.appIdentityLookupController.switcherAppName(for: application)).",
                isError: true
            )
        }
        return activated
    }

    func markApplicationUsed(_ application: NSRunningApplication) {
        guard let key = usageKey(for: application) else {
            return
        }
        app.switcherCoordinator.appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
    }

    func markSwitcherItemUsed(_ item: SwitcherItem) {
        if let application = item.application {
            markApplicationUsed(application)
        }

        guard let key = usageKey(for: item) else {
            return
        }
        app.switcherCoordinator.appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
    }

    func hideWindowSwitcher(restoreFocus: Bool = true) {
        app.switcherCoordinator.renderer.panel?.orderOut(nil)
        app.switcherCoordinator.isPreviewActivation = false
        app.switcherCoordinator.previewedApplication = nil
        app.switcherCoordinator.inputController.removeMonitors()

        if restoreFocus {
            if app.switcherCoordinator.didPreviewApplication {
                app.switcherCoordinator.activationService.restoreAppOrderSnapshot(
                    app.switcherCoordinator.appOrderSnapshot
                )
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
        app.switcherCoordinator.modifierStateMachine.reset()
        app.switcherCoordinator.searchController.resetSwitcherSearch()
    }

    func usageScore(for application: NSRunningApplication) -> TimeInterval {
        usageKey(for: application).flatMap { app.switcherCoordinator.appUsageOrder[$0] } ?? 0
    }

    func usageScore(for item: SwitcherItem) -> TimeInterval {
        usageKey(for: item).flatMap { app.switcherCoordinator.appUsageOrder[$0] } ?? 0
    }

    private func usageKey(for application: NSRunningApplication) -> String? {
        app.switcherCoordinator.appIdentityLookupController.switcherAppIdentifier(for: application)
    }

    private func usageKey(for item: SwitcherItem) -> String? {
        item.application.flatMap(usageKey(for:)) ?? item.id
    }
}
