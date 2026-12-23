import AppKit
import Foundation

final class SwitcherActivationController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func showOrAdvanceWindowSwitcher() {
        guard !NSScreen.screens.isEmpty else {
            return
        }
        app.switcherCoordinator.prepareForRuntime()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.inputSelectionController.selectSwitcherItem(offset: 1)
            return
        }

        app.switcherCoordinator.transitionController.cancel()
        app.switcherCoordinator.previousApplication =
            app.switcherCoordinator.activationService.capturePreviousApplication()
        app.switcherCoordinator.originConfigurationID = app.settings.selectedConfigurationID
        app.switcherCoordinator.didApplyCollectionWhileBrowsing = false
        app.switcherCoordinator.scrollAccumulator.reset()
        app.switcherCoordinator.lastMouseLocation = NSEvent.mouseLocation
        app.switcherCoordinator.selectedIndexByCollectionID.removeAll()
        app.switcherCoordinator.searchController.resetSwitcherSearch()

        let model = DesktopCollectionsProfiler.measure("Switcher.collectionModel", thresholdMs: 5) {
            app.switcherCoordinator.discoveryController.availableSwitcherCollectionModel()
        }
        app.switcherCoordinator.replaceCollectionModel(model)
        let appliedCachedSnapshot = app.switcherCoordinator.placementSnapshotController
            .applyCachedSnapshotIfAvailable(refreshSelection: false)
        guard app.switcherCoordinator.rows.contains(where: { !$0.items.isEmpty }) ||
                !app.switcherCoordinator.everywhereItems.isEmpty ||
                !app.switcherCoordinator.searchOnlyItems.isEmpty else {
            app.switcherCoordinator.previousApplication = nil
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
        DesktopCollectionsProfiler.measure("Switcher.firstRender", thresholdMs: 5) {
            app.switcherCoordinator.shouldDeferMissingPlacementStatus = !appliedCachedSnapshot
            app.switcherCoordinator.renderingController.renderSwitcherItems()
            app.switcherCoordinator.shouldDeferMissingPlacementStatus = false
        }
        app.switcherCoordinator.renderingController.showSwitcherPanel()
        app.switcherCoordinator.inputSelectionController.installSwitcherKeyMonitor()
        app.switcherCoordinator.placementController.scheduleSwitcherPlacementStatusRefresh()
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

    func activateSwitcherItem(for target: SwitcherIconClickTarget) {
        let rows = app.switcherCoordinator.rows
        guard let rowIndex = rows.firstIndex(where: {
            $0.configuration.id == target.rowConfigurationID
        }) else {
            return
        }

        let row = rows[rowIndex]
        let targetRowItems = app.switcherCoordinator.searchController.isActive ?
            app.switcherCoordinator.searchController.results(for: row) :
            row.items
        guard let resolution = SwitcherIconClickResolver.resolve(
            target,
            rows: rows,
            targetRowItems: targetRowItems
        ) else {
            return
        }

        if app.switcherCoordinator.selectedCollectionIndex != resolution.rowIndex {
            app.switcherCoordinator.inputSelectionController
                .rememberSelectedSwitcherIndexForCurrentCollection()
        }
        app.switcherCoordinator.selectedCollectionIndex = resolution.rowIndex
        app.switcherCoordinator.items = targetRowItems
        app.switcherCoordinator.selectedIndex = resolution.itemIndex
        app.switcherCoordinator.inputSelectionController
            .rememberSelectedSwitcherIndexForCurrentCollection()
        activateSwitcherItem(at: resolution.itemIndex)
    }

    func activateSwitcherItem(at index: Int) {
        guard app.switcherCoordinator.items.indices.contains(index) else {
            hideWindowSwitcher(restoreFocus: true)
            return
        }

        app.switcherCoordinator.selectedIndex = index
        let item = app.switcherCoordinator.items[app.switcherCoordinator.selectedIndex]
        if let rebasedIndex = app.switcherCoordinator.searchController.rebaseRemoteResultForActivation(item) {
            activateSwitcherItem(at: rebasedIndex)
            return
        }

        let collectionIndex = app.switcherCoordinator.selectedCollectionIndex
        let targetApplication = switcherRunningApplication(for: item)
        let effectiveCollectionIndex = effectiveCollectionIndex(at: collectionIndex)
        let collectionWindowPlan = effectiveCollectionIndex.flatMap { index in
            app.collectionWindowController.switcherPlan(
                for: item,
                application: targetApplication,
                configuration: app.switcherCoordinator.rows[index].configuration
            )
        }
        app.switcherCoordinator.transitionController.cancel()
        hideWindowSwitcher(restoreFocus: false)

        if let collectionWindowPlan,
           let effectiveCollectionIndex {
            activateCollectionWindowApp(
                collectionWindowPlan,
                item: item,
                collectionIndex: effectiveCollectionIndex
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
            _ = self.activateSwitcherItem(item, updateStatusOnFailure: true)
        }
        if didApplyCollection {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.26, execute: activate)
        } else {
            activate()
        }
    }

    private func activateCollectionWindowApp(
        _ plan: CollectionWindowSwitcherPlan,
        item: SwitcherItem,
        collectionIndex _: Int
    ) {
        var plan = plan
        let transitionController = app.switcherCoordinator.transitionController
        let request = transitionController.generation
        plan.isObsolete = { transitionController.generation != request }
        app.collectionWindowController.applyConfiguration(for: plan)
        app.collectionWindowController.performSwitcherPlanWithOutcome(plan) { [weak self, item] outcome in
            guard let self else {
                return
            }
            guard outcome.succeeded else {
                self.app.setStatus(
                    "Could not open \(plan.appName) for \(plan.configuration.name).",
                    isError: true
                )
                return
            }
            if plan.action != .launchApplication {
                self.markSwitcherItemUsed(item, applicationOverride: plan.application)
            }
            let verb = plan.action == .reuseWindow ? "Focused" : "Opened"
            guard outcome.reachedConfiguration else {
                self.app.setStatus(
                    "\(verb) \(plan.appName), but \(plan.configuration.name) did not become active.",
                    isError: true
                )
                return
            }
            self.app.setStatus(
                "\(verb) \(plan.appName) for \(plan.configuration.name)."
            )
        }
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
                desktopCollectionsDebugLog(
                    "resolved not-running switcher item to running app name=\(item.name) id=\(item.id) pid=\(application.processIdentifier)",
                    category: "Switcher"
                )
            }
            let activated = activateRunningSwitcherApplication(
                application,
                item: item,
                updateStatusOnFailure: updateStatusOnFailure
            )
            if activated {
                markSwitcherItemUsed(item, applicationOverride: application)
            }
            return activated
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
            desktopCollectionsDebugLog(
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

        let launchTarget = SwitcherLaunchTargetPolicy.resolution(for: launchURL) {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }
        switch launchTarget.strategy {
        case .applicationBundle:
            let applicationURL = launchTarget.launchURL
            let configuration = NSWorkspace.OpenConfiguration()
            let identityQuery = app.switcherCoordinator.appIdentityLookupController.switcherIdentityQuery(
                forStoredID: item.id
            )
            configuration.activates = true
            configuration.createsNewApplicationInstance = identityQuery.requiresExactApplicationInstance
            desktopCollectionsDebugLog(
                "launching app name=\(item.name) path=\(applicationURL.path) storedPath=\(launchURL.path) exactInstance=\(configuration.createsNewApplicationInstance)",
                category: "Switcher"
            )
            NSWorkspace.shared.openApplication(at: applicationURL, configuration: configuration) { [weak self, item] application, error in
                DispatchQueue.main.async {
                    if let application {
                        self?.markSwitcherItemUsed(item, applicationOverride: application)
                    } else if let error {
                        self?.app.setStatus("Could not launch \(item.name): \(error.localizedDescription)", isError: true)
                    }
                }
            }
            return true
        case .workspaceItem:
            let opened = NSWorkspace.shared.open(launchTarget.launchURL)
            if opened {
                markSwitcherItemUsed(item)
            }
            if !opened && updateStatusOnFailure {
                app.setStatus("Could not launch \(item.name).", isError: true)
            }
            return opened
        case .invalidDirectory:
            desktopCollectionsDebugLog(
                "refusing non-application directory launch name=\(item.name) path=\(launchURL.path)",
                category: "Switcher"
            )
            if updateStatusOnFailure {
                app.setStatus(
                    "Could not launch \(item.name): its saved target is a folder, not a launchable application.",
                    isError: true
                )
            }
            return false
        }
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

    /// Moves an app to the front of the recently used order.
    func markApplicationUsed(_ application: NSRunningApplication) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self, application] in
                self?.markApplicationUsed(application)
            }
            return
        }
        guard let key = usageKey(for: application) else {
            return
        }
        app.switcherCoordinator.appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
    }

    /// Also counts the pick in the activity statistics, which `markApplicationUsed` must not do.
    func markSwitcherItemUsed(
        _ item: SwitcherItem,
        applicationOverride: NSRunningApplication? = nil
    ) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self, item, applicationOverride] in
                self?.markSwitcherItemUsed(item, applicationOverride: applicationOverride)
            }
            return
        }

        let application = applicationOverride ?? item.application
        let applicationKey = application.flatMap(usageKey(for:))
        let primaryKey = item.id.isEmpty ? applicationKey : item.id
        guard let primaryKey else {
            return
        }
        let now = Date().timeIntervalSinceReferenceDate
        app.switcherCoordinator.appUsageOrder[primaryKey] = now
        if let applicationKey {
            app.switcherCoordinator.appUsageOrder[applicationKey] = now
        }
        app.switcherCoordinator.usageController.recordUsage(
            for: primaryKey,
            displayName: item.name,
            relatedKeys: applicationKey.map { [$0] } ?? []
        )
    }

    /// Displays that are changing or locked must not get desktop shortcuts, so they pass `restoreCollection: false`.
    func hideWindowSwitcher(restoreFocus: Bool = true, restoreCollection: Bool = true) {
        app.switcherCoordinator.renderer.panel?.orderOut(nil)
        app.switcherCoordinator.renderer.clearRenderedState()
        app.switcherCoordinator.inputController.removeMonitors()

        if restoreFocus {
            if restoreCollection {
                restoreBrowsedCollectionIfNeeded()
            }
            if let switcherPreviousApplication = app.switcherCoordinator.previousApplication,
               !switcherPreviousApplication.isTerminated {
                switcherPreviousApplication.activate(options: [])
            }
        }

        app.switcherCoordinator.previousApplication = nil
        app.switcherCoordinator.originConfigurationID = nil
        app.switcherCoordinator.didApplyCollectionWhileBrowsing = false
        app.switcherCoordinator.returnCollectionIndexBeforeEverywhere = nil
        app.switcherCoordinator.lastMouseLocation = nil
        app.switcherCoordinator.scrollAccumulator.reset()
        app.switcherCoordinator.modifierStateMachine.reset()
        app.switcherCoordinator.searchController.resetSwitcherSearch()
    }

    private func restoreBrowsedCollectionIfNeeded() {
        guard app.switcherCoordinator.didApplyCollectionWhileBrowsing,
              let originID = app.switcherCoordinator.originConfigurationID,
              originID != app.settings.selectedConfigurationID,
              let originConfiguration = app.settings.configurations.first(where: { $0.id == originID }) else {
            return
        }
        try? app.settingsService.selectConfiguration(id: originID)
        app.saveSettings()
        app.collectionsController.refreshAll()
        app.collectionActionsController.apply(configuration: originConfiguration)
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
