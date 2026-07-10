import AppKit
import Foundation

final class SwitcherBlocklistController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func switcherBlocklistCandidateEntries() -> [(SwitcherBlockedApp, NSRunningApplication)] {
        let blockedIDs = Set(app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist.map(\.id))
        let allRecords = app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        let records = allRecords
            .filter {
                !app.switcherCoordinator.appIdentityLookupController.switcherRecord(
                    $0,
                    isAssignedBy: blockedIDs,
                    runningRecords: allRecords
                )
            }
            .sorted {
                app.switcherCoordinator.appIdentityLookupController.sortSwitcherApplications($0.application, $1.application)
            }
        app.switcherCoordinator.discoveryDiagnosticsController.logSwitcherDuplicateAppRecords(records, context: "blocklist candidates")
        return records.map { record in
            return (
                SwitcherBlockedApp(id: record.id, name: app.switcherCoordinator.appIdentityLookupController.switcherAppName(for: record)),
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

            let label = copyableLabel(entry.name)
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
            removeButton.toolTip = "Remove \(entry.name) from the switcher blocklist."

            row.addArrangedSubview(label)
            row.addArrangedSubview(removeButton)
            app.settingsUI.appSwitcher.blocklistStack.addArrangedSubview(row)
        }
    }

    func refreshVisibleSwitcherAfterBlocklistChange() {
        guard app.switcherCoordinator.panel?.isVisible == true else {
            return
        }

        let previousSelectedRowID = app.switcherCoordinator.renderingController.selectedSwitcherRow()?.configuration.id
        app.switcherCoordinator.replaceCollectionModel(
            app.switcherCoordinator.discoveryController.availableSwitcherCollectionModel()
        )
        guard app.switcherCoordinator.rows.contains(where: { !$0.items.isEmpty }) ||
                !app.switcherCoordinator.session.everywhereItems.isEmpty else {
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
        guard !app.switcherCoordinator.items.isEmpty else {
            app.switcherCoordinator.activationController.hideWindowSwitcher()
            return
        }

        app.switcherCoordinator.selectedIndex = min(app.switcherCoordinator.selectedIndex, app.switcherCoordinator.items.count - 1)
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        app.switcherCoordinator.renderingController.showSwitcherPanel()
    }

    func refreshVisibleSwitcherAfterAssignmentChange() {
        guard app.switcherCoordinator.panel?.isVisible == true else {
            return
        }

        let previousSelectedRowID = app.switcherCoordinator.renderingController.selectedSwitcherRow()?.configuration.id
        app.switcherCoordinator.replaceCollectionModel(
            app.switcherCoordinator.discoveryController.availableSwitcherCollectionModel()
        )
        guard app.switcherCoordinator.rows.contains(where: { !$0.items.isEmpty }) ||
                !app.switcherCoordinator.session.everywhereItems.isEmpty else {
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
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        app.switcherCoordinator.renderingController.showSwitcherPanel()
    }
}
