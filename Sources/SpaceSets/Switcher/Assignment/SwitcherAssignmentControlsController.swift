import AppKit
import Foundation

final class SwitcherAssignmentControlsController: NSObject {
    private unowned let app: AppCoordinator
    private var renderedApplicationSignature: [String]?

    init(app: AppCoordinator) {
        self.app = app
    }

    func refreshAppSwitcherControlsIfNeeded() {
        let snapshot = app.switcherCoordinator.settingsAppSnapshotController.snapshot()
        guard renderedApplicationSignature != snapshot.applicationSignature else {
            return
        }
        renderAppSwitcherControls(snapshot)
    }

    func refreshAppSwitcherControls(forceDiscovery: Bool = false) {
        renderAppSwitcherControls(
            app.switcherCoordinator.settingsAppSnapshotController.snapshot(
                forceRefresh: forceDiscovery
            )
        )
    }

    private func renderAppSwitcherControls(_ snapshot: SwitcherSettingsAppSnapshot) {
        refreshSwitcherBlocklistControls(runningRecords: snapshot.runningRecords)
        refreshSwitcherAssignmentControls(runningRecords: snapshot.runningRecords)
        renderedApplicationSignature = snapshot.applicationSignature
    }

    func refreshSwitcherBlocklistControls(runningRecords: [SwitcherRunningAppRecord]? = nil) {
        guard app.settingsUI.appSwitcher.blocklistPopup != nil,
              app.settingsUI.appSwitcher.blocklistAddButton != nil,
              app.settingsUI.appSwitcher.blocklistStack != nil else {
            return
        }

        app.settingsUI.appSwitcher.blocklistPopup.removeAllItems()
        let records = runningRecords ??
            app.switcherCoordinator.settingsAppSnapshotController.snapshot().runningRecords
        let candidates = app.switcherCoordinator.blocklistController.switcherBlocklistCandidateEntries(
            runningRecords: records
        )
        if candidates.isEmpty {
            app.settingsUI.appSwitcher.blocklistPopup.addItem(withTitle: "No visible apps to hide")
            app.settingsUI.appSwitcher.blocklistPopup.isEnabled = false
            app.settingsUI.appSwitcher.blocklistAddButton.isEnabled = false
        } else {
            for (entry, application) in candidates {
                let displayName = app.switcherCoordinator.appIdentityLookupController.switcherDisplayName(
                    for: SwitcherKnownApp(id: entry.id, name: entry.name)
                )
                app.settingsUI.appSwitcher.blocklistPopup.addItem(withTitle: displayName)
                let item = app.settingsUI.appSwitcher.blocklistPopup.lastItem
                item?.representedObject = entry
                item?.image = app.switcherCoordinator.appIdentityLookupController.switcherIcon(for: application)
            }
            app.settingsUI.appSwitcher.blocklistPopup.isEnabled = true
            app.settingsUI.appSwitcher.blocklistAddButton.isEnabled = true
        }

        app.switcherCoordinator.blocklistController.rebuildSwitcherBlocklistRows()
    }

    func refreshSwitcherAssignmentControls(runningRecords: [SwitcherRunningAppRecord]? = nil) {
        guard app.settingsUI.appSwitcher.assignmentCandidateGrid != nil,
              app.settingsUI.appSwitcher.assignmentCollectionStack != nil,
              app.settingsUI.appSwitcher.assignmentToggleAllButton != nil,
              app.settingsUI.appSwitcher.assignmentAddHighlightedButton != nil,
              app.settingsUI.appSwitcher.assignmentClearHighlightsButton != nil,
              app.settingsUI.appSwitcher.assignmentRootStack != nil,
              app.settingsUI.appSwitcher.assignmentRowsStack != nil,
              app.settingsUI.appSwitcher.windowPerCollectionGrid != nil,
              app.settingsUI.appSwitcher.configuredAppsGrid != nil else {
            return
        }

        let checkedCollectionIDs = app.switcherCoordinator.assignmentRowsController.selectedSwitcherAssignmentCollectionIDs()
        let records = runningRecords ??
            app.switcherCoordinator.settingsAppSnapshotController.snapshot().runningRecords
        let candidates = app.switcherCoordinator.assignmentRowsController.switcherAssignmentCandidateEntries(
            runningRecords: records
        )
        let availableIDs = Set(candidates.map { $0.0.id })
        app.switcherCoordinator.highlightedAssignmentAppIDs.formIntersection(availableIDs)

        app.settingsUI.appSwitcher.assignmentCandidateGrid.items = candidates.map { entry, application in
            let appEntry = entry
            let displayName = app.switcherCoordinator.appIdentityLookupController.switcherDisplayName(for: appEntry)
            return SwitcherAppGridItem(
                id: appEntry.id,
                title: displayName,
                icon: app.switcherCoordinator.appIdentityLookupController.switcherIcon(for: application),
                isHighlighted: app.switcherCoordinator.highlightedAssignmentAppIDs.contains(appEntry.id),
                toolTip: "Click to highlight \(displayName) for batch assignment.",
                removeToolTip: nil,
                renameToolTip: "Rename \(displayName) in SpaceSets.",
                onActivate: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController.toggleHighlightedSwitcherAssignmentApp(appEntry)
                },
                onRename: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController.renameSwitcherApplication(appEntry)
                },
                onRemove: nil
            )
        }

        rebuildSwitcherAssignmentCollectionCheckboxes(checkedCollectionIDs: checkedCollectionIDs)
        app.settingsUI.appSwitcher.assignmentToggleAllButton.isEnabled = !app.settings.configurations.isEmpty
        app.settingsUI.appSwitcher.assignmentAddHighlightedButton.isEnabled =
            !app.switcherCoordinator.highlightedAssignmentAppIDs.isEmpty &&
            !app.settings.configurations.isEmpty
        app.settingsUI.appSwitcher.assignmentClearHighlightsButton.isEnabled =
            !app.switcherCoordinator.highlightedAssignmentAppIDs.isEmpty

        app.switcherCoordinator.assignmentRowsController.rebuildSwitcherAssignmentRows(runningRecords: records)
        app.switcherCoordinator.assignmentRowsController.rebuildWindowPerCollectionGrid(runningRecords: records)
        app.switcherCoordinator.assignmentRowsController.rebuildConfiguredAppsGrid(runningRecords: records)
        app.settingsWindowCoordinator.scheduleSettingsTabLayout()
    }

    @objc func toggleAllSwitcherAssignmentCollections(_ sender: Any?) {
        let switches = switcherAssignmentCollectionSwitches()
        guard !switches.isEmpty else {
            return
        }

        let shouldEnableAll = switches.contains { $0.state != .on }
        for switchControl in switches {
            switchControl.state = shouldEnableAll ? .on : .off
        }
    }

    func rebuildSwitcherAssignmentCollectionCheckboxes(checkedCollectionIDs: Set<String>) {
        for subview in app.settingsUI.appSwitcher.assignmentCollectionStack.arrangedSubviews {
            app.settingsUI.appSwitcher.assignmentCollectionStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        app.settingsUI.appSwitcher.assignmentCollectionStack.addArrangedSubview(switcherAssignmentCollectionSwitchRow(
            title: "Every Collection (Quick Access)",
            identifier: AppCoordinator.switcherQuickAccessKey,
            isOn: checkedCollectionIDs.contains(AppCoordinator.switcherQuickAccessKey),
            toolTip: "Add the app to the quick-access row. This is independent from its individual collection assignments."
        ))

        for configuration in app.settings.configurations {
            app.settingsUI.appSwitcher.assignmentCollectionStack.addArrangedSubview(switcherAssignmentCollectionSwitchRow(
                title: configuration.name,
                identifier: configuration.id.uuidString,
                isOn: checkedCollectionIDs.contains(configuration.id.uuidString),
                toolTip: "Assign the selected app to \(configuration.name)."
            ))
        }
    }

    func switcherAssignmentCollectionSwitchRow(
        title: String,
        identifier: String,
        isOn: Bool,
        toolTip: String
    ) -> NSView {
        let switchControl = settingsSwitch()
        switchControl.identifier = NSUserInterfaceItemIdentifier(identifier)
        switchControl.state = isOn ? .on : .off
        return switchRow(title, switchControl: switchControl, toolTip: toolTip)
    }

    func switcherAssignmentCollectionSwitches() -> [NSSwitch] {
        guard app.settingsUI.appSwitcher.assignmentCollectionStack != nil else {
            return []
        }
        return app.settingsUI.appSwitcher.assignmentCollectionStack.arrangedSubviews.compactMap { arrangedSubview in
            if let switchControl = arrangedSubview as? NSSwitch {
                return switchControl
            }
            return arrangedSubview.subviews.compactMap { $0 as? NSSwitch }.first
        }
    }

    func makeAppSwitcherTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("App Switcher"))
        addSettingsGroup(
            title: "Switcher App Collections",
            description: "Choose running apps, then assign them to Quick Access or one or more desktop collections.",
            to: stack,
            content: addSwitcherAssignmentSection
        )
        addSettingsGroup(
            title: "Window per Collection",
            description: "These apps open or select a separate window for the active collection instead of sharing one window everywhere.",
            to: stack,
            content: addWindowPerCollectionSection
        )
        addSettingsGroup(
            title: "Configured Apps",
            description: "Every app identity saved by SpaceSets. Use the red x to permanently forget an app from all SpaceSets configuration.",
            to: stack,
            content: addConfiguredAppsSection
        )
        addSettingsGroup(
            title: "Hidden Switcher Apps",
            description: "Hide apps from Option+Tab without removing their other SpaceSets configuration.",
            to: stack,
            content: addSwitcherBlocklistSection
        )
        return makeTabContainer(stack)
    }

    func addWindowPerCollectionSection(to stack: NSStackView) {
        app.settingsUI.appSwitcher.windowPerCollectionGrid = SwitcherAppGridView()
        app.settingsUI.appSwitcher.windowPerCollectionGrid.emptyMessage = "No assigned apps."
        stack.addArrangedSubview(app.settingsUI.appSwitcher.windowPerCollectionGrid)
        app.settingsUI.appSwitcher.windowPerCollectionGrid.widthAnchor
            .constraint(equalTo: stack.widthAnchor).isActive = true
    }

    func addConfiguredAppsSection(to stack: NSStackView) {
        app.settingsUI.appSwitcher.configuredAppsGrid = SwitcherAppGridView()
        app.settingsUI.appSwitcher.configuredAppsGrid.emptyMessage = "No apps are currently saved in SpaceSets."
        stack.addArrangedSubview(app.settingsUI.appSwitcher.configuredAppsGrid)
        app.settingsUI.appSwitcher.configuredAppsGrid.widthAnchor
            .constraint(equalTo: stack.widthAnchor).isActive = true

        let revealSettingsButton = NSButton(
            title: "Reveal Settings File",
            target: app.systemController,
            action: #selector(SystemController.revealSettingsFile(_:))
        )
        revealSettingsButton.image = NSImage(
            systemSymbolName: "doc.text.magnifyingglass",
            accessibilityDescription: "Reveal Settings File"
        )
        revealSettingsButton.imagePosition = .imageLeading
        revealSettingsButton.bezelStyle = .rounded
        revealSettingsButton.toolTip =
            "Reveal settings.json in Finder. Quit SpaceSets before editing the file manually."
        stack.addArrangedSubview(revealSettingsButton)
    }

    func addSwitcherBlocklistSection(to stack: NSStackView) {
        let pickerRow = horizontalRow()
        app.settingsUI.appSwitcher.blocklistPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        app.settingsUI.appSwitcher.blocklistPopup.widthAnchor.constraint(equalToConstant: 250).isActive = true
        app.settingsUI.appSwitcher.blocklistPopup.toolTip =
            "Choose one of the currently visible switcher apps to hide from the SpaceSets app switcher."

        app.settingsUI.appSwitcher.blocklistAddButton = NSButton(
            title: "Hide App",
            target: app.switcherCoordinator.assignmentActionsController,
            action: #selector(SwitcherAssignmentActionsController.addSelectedSwitcherBlockedApp(_:))
        )
        app.settingsUI.appSwitcher.blocklistAddButton.bezelStyle = .rounded
        app.settingsUI.appSwitcher.blocklistAddButton.toolTip = "Add the selected app to the switcher blocklist."

        let refreshButton = NSButton(
            title: "Refresh Apps",
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.refreshBlocklistOptions(_:))
        )
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "Rescan the apps currently available to the SpaceSets switcher."

        pickerRow.addArrangedSubview(app.settingsUI.appSwitcher.blocklistPopup)
        pickerRow.addArrangedSubview(app.settingsUI.appSwitcher.blocklistAddButton)
        pickerRow.addArrangedSubview(refreshButton)
        stack.addArrangedSubview(pickerRow)

        app.settingsUI.appSwitcher.blocklistStack = intrinsicHeightVerticalStack(spacing: 4)
        stack.addArrangedSubview(app.settingsUI.appSwitcher.blocklistStack)
    }

    func addSwitcherAssignmentSection(to stack: NSStackView) {
        app.settingsUI.appSwitcher.assignmentRootStack = stack

        let controlsRow = horizontalRow()
        app.settingsUI.appSwitcher.assignmentToggleAllButton = NSButton(
            title: "Toggle All",
            target: self,
            action: #selector(toggleAllSwitcherAssignmentCollections(_:))
        )
        app.settingsUI.appSwitcher.assignmentToggleAllButton.bezelStyle = .rounded
        app.settingsUI.appSwitcher.assignmentToggleAllButton.toolTip =
            "Toggle all independent quick-access and collection targets for the next app you add."

        app.settingsUI.appSwitcher.assignmentAddHighlightedButton = NSButton(
            title: "Add Highlighted",
            target: app.switcherCoordinator.assignmentActionsController,
            action: #selector(SwitcherAssignmentActionsController.addHighlightedSwitcherAssignmentApps(_:))
        )
        app.settingsUI.appSwitcher.assignmentAddHighlightedButton.bezelStyle = .rounded
        app.settingsUI.appSwitcher.assignmentAddHighlightedButton.toolTip =
            "Add all highlighted apps to the checked collection targets."

        app.settingsUI.appSwitcher.assignmentClearHighlightsButton = NSButton(
            title: "Clear Highlights",
            target: app.switcherCoordinator.assignmentActionsController,
            action: #selector(SwitcherAssignmentActionsController.clearHighlightedSwitcherAssignmentApps(_:))
        )
        app.settingsUI.appSwitcher.assignmentClearHighlightsButton.bezelStyle = .rounded
        app.settingsUI.appSwitcher.assignmentClearHighlightsButton.toolTip =
            "Remove all app highlights in this section."

        let refreshButton = NSButton(
            title: "Refresh Apps",
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.refreshAssignmentOptions(_:))
        )
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "Rescan currently running apps available for switcher collection assignment."

        controlsRow.addArrangedSubview(app.settingsUI.appSwitcher.assignmentToggleAllButton)
        controlsRow.addArrangedSubview(app.settingsUI.appSwitcher.assignmentAddHighlightedButton)
        controlsRow.addArrangedSubview(app.settingsUI.appSwitcher.assignmentClearHighlightsButton)
        controlsRow.addArrangedSubview(refreshButton)
        stack.addArrangedSubview(controlsRow)

        app.settingsUI.appSwitcher.assignmentCollectionStack = NSStackView()
        app.settingsUI.appSwitcher.assignmentCollectionStack.orientation = .horizontal
        app.settingsUI.appSwitcher.assignmentCollectionStack.alignment = .centerY
        app.settingsUI.appSwitcher.assignmentCollectionStack.spacing = 10
        stack.addArrangedSubview(app.settingsUI.appSwitcher.assignmentCollectionStack)

        app.settingsUI.appSwitcher.assignmentCandidateGrid = SwitcherAppGridView()
        app.settingsUI.appSwitcher.assignmentCandidateGrid.emptyMessage = "No running apps available."
        stack.addArrangedSubview(app.settingsUI.appSwitcher.assignmentCandidateGrid)
        app.settingsUI.appSwitcher.assignmentCandidateGrid.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        app.settingsUI.appSwitcher.assignmentRowsStack = intrinsicHeightVerticalStack(spacing: 10)
        stack.addArrangedSubview(app.settingsUI.appSwitcher.assignmentRowsStack)
        app.settingsUI.appSwitcher.assignmentRowsStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func addSettingsGroup(
        title: String,
        description: String,
        to rootStack: NSStackView,
        content: (NSStackView) -> Void
    ) {
        let contentStack = intrinsicHeightVerticalStack(spacing: 10)

        let descriptionLabel = copyableLabel(description)
        descriptionLabel.font = .systemFont(ofSize: 12)
        descriptionLabel.textColor = .secondaryLabelColor
        descriptionLabel.maximumNumberOfLines = 0
        descriptionLabel.lineBreakMode = .byWordWrapping
        contentStack.addArrangedSubview(descriptionLabel)
        descriptionLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        content(contentStack)

        let box = NSBox()
        box.boxType = .custom
        box.title = title
        box.titlePosition = .atTop
        box.titleFont = .systemFont(ofSize: 13, weight: .semibold)
        box.borderColor = .separatorColor
        box.cornerRadius = 6
        box.fillColor = NSColor.controlBackgroundColor.withAlphaComponent(0.35)
        box.contentViewMargins = NSSize(width: 14, height: 12)
        box.contentView = contentStack
        box.setContentHuggingPriority(.required, for: .vertical)
        rootStack.addArrangedSubview(box)
        box.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true
    }
}
