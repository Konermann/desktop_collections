import AppKit
import Foundation

final class SwitcherAssignmentControlsController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func refreshSwitcherBlocklistControls() {
        let profiler = SpaceSetsProfiler("SettingsWindow.refreshSwitcherBlocklist")
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        guard app.settingsUI.appSwitcher.blocklistPopup != nil,
              app.settingsUI.appSwitcher.blocklistAddButton != nil,
              app.settingsUI.appSwitcher.blocklistStack != nil else {
            profileResult = "result=no_controls"
            return
        }

        app.settingsUI.appSwitcher.blocklistPopup.removeAllItems()
        let candidates = profiler.measure("candidate_entries") {
            app.switcherCoordinator.blocklistController.switcherBlocklistCandidateEntries()
        }
        if candidates.isEmpty {
            app.settingsUI.appSwitcher.blocklistPopup.addItem(withTitle: "No visible apps to hide")
            app.settingsUI.appSwitcher.blocklistPopup.isEnabled = false
            app.settingsUI.appSwitcher.blocklistAddButton.isEnabled = false
        } else {
            profiler.measure("populate_popup", metadata: "candidates=\(candidates.count)") {
                for (entry, application) in candidates {
                    app.settingsUI.appSwitcher.blocklistPopup.addItem(withTitle: entry.name)
                    let item = app.settingsUI.appSwitcher.blocklistPopup.lastItem
                    item?.representedObject = entry
                    item?.image = app.switcherCoordinator.appIdentityLookupController.switcherIcon(for: application)
                }
            }
            app.settingsUI.appSwitcher.blocklistPopup.isEnabled = true
            app.settingsUI.appSwitcher.blocklistAddButton.isEnabled = true
        }

        profiler.measure("rebuild_rows") {
            app.switcherCoordinator.blocklistController.rebuildSwitcherBlocklistRows()
        }
        profileResult = "result=ok candidates=\(candidates.count)"
    }

    func refreshSwitcherAssignmentControls() {
        let profiler = SpaceSetsProfiler("SettingsWindow.refreshSwitcherAssignment")
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        guard app.settingsUI.appSwitcher.assignmentCandidateGrid != nil,
              app.settingsUI.appSwitcher.assignmentCollectionStack != nil,
              app.settingsUI.appSwitcher.assignmentToggleAllButton != nil,
              app.settingsUI.appSwitcher.assignmentAddHighlightedButton != nil,
              app.settingsUI.appSwitcher.assignmentClearHighlightsButton != nil,
              app.settingsUI.appSwitcher.assignmentStack != nil else {
            profileResult = "result=no_controls"
            return
        }

        let checkedCollectionIDs = app.switcherCoordinator.assignmentRowsController.selectedSwitcherAssignmentCollectionIDs()
        let runningRecords = profiler.measure("running_records") {
            app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        }
        let candidates = profiler.measure("candidate_entries") {
            app.switcherCoordinator.assignmentRowsController.switcherAssignmentCandidateEntries(runningRecords: runningRecords)
        }
        let availableIDs = Set(candidates.map { $0.0.id })
        app.switcherCoordinator.highlightedAssignmentAppIDs.formIntersection(availableIDs)

        profiler.measure("populate_candidate_grid", metadata: "candidates=\(candidates.count)") {
            app.settingsUI.appSwitcher.assignmentCandidateGrid.items = candidates.map { entry, application in
                let appEntry = entry
                return SwitcherAppGridItem(
                    id: appEntry.id,
                    title: appEntry.name,
                    icon: app.switcherCoordinator.appIdentityLookupController.switcherIcon(for: application),
                    isHighlighted: app.switcherCoordinator.highlightedAssignmentAppIDs.contains(appEntry.id),
                    toolTip: "Click to highlight \(appEntry.name) for batch assignment.",
                    removeToolTip: nil,
                    onActivate: { [weak self] in
                        self?.app.switcherCoordinator.assignmentActionsController.toggleHighlightedSwitcherAssignmentApp(appEntry)
                    },
                    onRemove: nil
                )
            }
        }

        profiler.measure("rebuild_collection_checkboxes", metadata: "checked=\(checkedCollectionIDs.count)") {
            rebuildSwitcherAssignmentCollectionCheckboxes(checkedCollectionIDs: checkedCollectionIDs)
        }
        app.settingsUI.appSwitcher.assignmentToggleAllButton.isEnabled = !app.settings.configurations.isEmpty
        app.settingsUI.appSwitcher.assignmentAddHighlightedButton.isEnabled =
            !app.switcherCoordinator.highlightedAssignmentAppIDs.isEmpty &&
            !app.settings.configurations.isEmpty
        app.settingsUI.appSwitcher.assignmentClearHighlightsButton.isEnabled =
            !app.switcherCoordinator.highlightedAssignmentAppIDs.isEmpty

        profiler.measure("rebuild_assignment_rows") {
            app.switcherCoordinator.assignmentRowsController.rebuildSwitcherAssignmentRows(runningRecords: runningRecords)
        }
        profiler.measure("schedule_layout") {
            app.settingsWindowCoordinator.scheduleSettingsTabLayout()
        }
        profileResult = "result=ok candidates=\(candidates.count) highlighted=\(app.switcherCoordinator.highlightedAssignmentAppIDs.count)"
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
            title: "Every Collection",
            identifier: AppCoordinator.switcherEveryCollectionKey,
            isOn: checkedCollectionIDs.contains(AppCoordinator.switcherEveryCollectionKey),
            toolTip: "Apps assigned here appear in every switcher collection and are hidden from the individual collection sections."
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

        let assignmentSection = makeSwitcherAssignmentSection()
        stack.addArrangedSubview(assignmentSection)
        assignmentSection.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let blocklistSection = makeSwitcherBlocklistSection()
        stack.addArrangedSubview(blocklistSection)
        return makeTabContainer(stack)
    }

    func makeSwitcherBlocklistSection() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7

        stack.addArrangedSubview(sectionTitle("Hidden Switcher Apps"))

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

        app.settingsUI.appSwitcher.blocklistStack = NSStackView()
        app.settingsUI.appSwitcher.blocklistStack.orientation = .vertical
        app.settingsUI.appSwitcher.blocklistStack.alignment = .leading
        app.settingsUI.appSwitcher.blocklistStack.spacing = 4
        stack.addArrangedSubview(app.settingsUI.appSwitcher.blocklistStack)

        return stack
    }

    func makeSwitcherAssignmentSection() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false

        stack.addArrangedSubview(sectionTitle("Switcher App Collections"))

        let controlsRow = horizontalRow()
        app.settingsUI.appSwitcher.assignmentToggleAllButton = NSButton(
            title: "Toggle All",
            target: self,
            action: #selector(toggleAllSwitcherAssignmentCollections(_:))
        )
        app.settingsUI.appSwitcher.assignmentToggleAllButton.bezelStyle = .rounded
        app.settingsUI.appSwitcher.assignmentToggleAllButton.toolTip =
            "Toggle all collection targets for the next app you add. If Every Collection is checked, it takes precedence."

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

        app.settingsUI.appSwitcher.assignmentStack = NSStackView()
        app.settingsUI.appSwitcher.assignmentStack.orientation = .vertical
        app.settingsUI.appSwitcher.assignmentStack.alignment = .leading
        app.settingsUI.appSwitcher.assignmentStack.spacing = 12
        stack.addArrangedSubview(app.settingsUI.appSwitcher.assignmentStack)
        app.settingsUI.appSwitcher.assignmentStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        return stack
    }
}
