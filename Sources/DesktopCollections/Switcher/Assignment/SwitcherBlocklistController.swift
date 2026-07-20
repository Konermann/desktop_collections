import AppKit
import Foundation

final class SwitcherBlocklistController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func switcherBlocklistCandidateEntries(
        runningRecords: [SwitcherRunningAppRecord]? = nil
    ) -> [(SwitcherBlockedApp, NSRunningApplication)] {
        let blockedIDs = Set(app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist.map(\.id))
        let allRecords = runningRecords ??
            app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        let records = app.switcherCoordinator.appIdentityLookupController.sortedCandidateRecords(
            in: allRecords,
            excluding: blockedIDs
        )
        app.switcherCoordinator.discoveryDiagnosticsController.logSwitcherDuplicateAppRecords(records, context: "blocklist candidates")
        return records.map { record in
            let name = app.switcherCoordinator.appIdentityLookupController.switcherOriginalName(for: record)
            return (
                SwitcherBlockedApp(
                    id: record.id,
                    name: record.usesRuntimeIdentifier ?
                        "\(name) (PID \(record.application.processIdentifier))" : name
                ),
                record.application
            )
        }
    }

    func rebuildSwitcherBlocklistRows() {
        guard app.settingsUI.appSwitcher.blocklistStack != nil else {
            return
        }

        for subview in app.settingsUI.appSwitcher.blocklistStack.arrangedSubviews {
            app.settingsUI.appSwitcher.blocklistStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        let entries = app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist
        guard !entries.isEmpty else {
            let emptyLabel = copyableLabel("No hidden apps.")
            emptyLabel.textColor = .secondaryLabelColor
            emptyLabel.font = .systemFont(ofSize: 12)
            app.settingsUI.appSwitcher.blocklistStack.addArrangedSubview(emptyLabel)
            return
        }

        for entry in entries {
            let row = horizontalRow()

            let displayName = app.switcherCoordinator.appIdentityLookupController.switcherDisplayName(
                for: SwitcherKnownApp(id: entry.id, name: entry.name)
            )
            let label = copyableLabel(displayName)
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = entry.id
            label.widthAnchor.constraint(equalToConstant: 250).isActive = true

            let removeButton = NSButton(
                title: "Show",
                target: app.switcherCoordinator.assignmentActionsController,
                action: #selector(SwitcherAssignmentActionsController.removeSwitcherBlockedApp(_:))
            )
            removeButton.bezelStyle = .rounded
            removeButton.identifier = NSUserInterfaceItemIdentifier(entry.id)
            removeButton.toolTip = "Remove \(displayName) from the switcher blocklist."

            row.addArrangedSubview(label)
            row.addArrangedSubview(removeButton)
            app.settingsUI.appSwitcher.blocklistStack.addArrangedSubview(row)
        }
    }

    func refreshVisibleSwitcherAfterSettingsChange(closeWhenSelectionIsEmpty: Bool = false) {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }

        let previousSelectedRowID = app.switcherCoordinator.renderingController.selectedSwitcherRow()?.configuration.id
        app.switcherCoordinator.replaceCollectionModel(
            app.switcherCoordinator.discoveryController.availableSwitcherCollectionModel()
        )
        guard app.switcherCoordinator.rows.contains(where: { !$0.items.isEmpty }) ||
                !app.switcherCoordinator.everywhereItems.isEmpty ||
                !app.switcherCoordinator.searchOnlyItems.isEmpty else {
            app.switcherCoordinator.activationController.hideWindowSwitcher()
            return
        }

        if let previousSelectedRowID,
           let rowIndex = app.switcherCoordinator.rows.firstIndex(where: { $0.configuration.id == previousSelectedRowID }) {
            app.switcherCoordinator.selectedCollectionIndex = rowIndex
        } else {
            app.switcherCoordinator.selectedCollectionIndex = min(app.switcherCoordinator.selectedCollectionIndex, app.switcherCoordinator.rows.count - 1)
        }
        app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
        if closeWhenSelectionIsEmpty && app.switcherCoordinator.items.isEmpty {
            app.switcherCoordinator.activationController.hideWindowSwitcher()
            return
        }

        if !app.switcherCoordinator.items.isEmpty {
            app.switcherCoordinator.selectedIndex = min(
                app.switcherCoordinator.selectedIndex,
                app.switcherCoordinator.items.count - 1
            )
        }
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        app.switcherCoordinator.renderingController.showSwitcherPanel()
    }
}
