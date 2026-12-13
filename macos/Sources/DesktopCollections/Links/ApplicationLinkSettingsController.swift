import AppKit
import Foundation

final class ApplicationLinkSettingsController: NSObject {
    private unowned let app: AppCoordinator
    private weak var candidatePopup: NSPopUpButton?
    private weak var addButton: NSButton?
    private weak var targetsStack: NSStackView?
    private weak var sanitizerSwitch: NSSwitch?

    init(app: AppCoordinator) {
        self.app = app
    }

    func addSettingsGroups(to rootStack: NSStackView) {
        addSettingsGroup(
            title: "Application Links",
            description: "Allow generated desktop-collections:// links to open only the applications listed here.",
            to: rootStack,
            content: addApplicationLinkControls
        )
        addSettingsGroup(
            title: "Link Security",
            description: "Incoming application links are parsed as URLs and are never executed as commands.",
            to: rootStack,
            content: addSecurityControls
        )
    }

    func refreshControls(forceDiscovery: Bool = false) {
        sanitizerSwitch?.state = (app.settings.sanitizeIncomingAppLinks ?? true) ? .on : .off
        rebuildCandidates(forceDiscovery: forceDiscovery)
        rebuildTargets()
    }

    private func addApplicationLinkControls(to stack: NSStackView) {
        let pickerRow = horizontalRow()
        let candidatePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        candidatePopup.widthAnchor.constraint(equalToConstant: 360).isActive = true
        candidatePopup.toolTip = "Choose an application to permit as a Desktop Collections link target."
        self.candidatePopup = candidatePopup
        pickerRow.addArrangedSubview(candidatePopup)

        let addButton = NSButton(
            title: "Allow App",
            target: self,
            action: #selector(addSelectedTarget(_:))
        )
        addButton.bezelStyle = .rounded
        addButton.toolTip = "Add the selected application to the application-link allowlist."
        self.addButton = addButton
        pickerRow.addArrangedSubview(addButton)

        let refreshButton = NSButton(
            title: "Refresh Apps",
            target: self,
            action: #selector(refreshApps(_:))
        )
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "Rescan running and configured applications."
        pickerRow.addArrangedSubview(refreshButton)
        stack.addArrangedSubview(pickerRow)

        let targetsStack = intrinsicHeightVerticalStack(spacing: 6)
        self.targetsStack = targetsStack
        stack.addArrangedSubview(targetsStack)
        refreshControls()
    }

    private func addSecurityControls(to stack: NSStackView) {
        let sanitizerSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleSanitization(_:))
        )
        self.sanitizerSwitch = sanitizerSwitch
        stack.addArrangedSubview(switchRow(
            "Sanitize Incoming App Links",
            switchControl: sanitizerSwitch,
            toolTip: "On by default. Restrict VS Code links and generic payloads to URL forms declared safe for the selected application."
        ))
        sanitizerSwitch.state = (app.settings.sanitizeIncomingAppLinks ?? true) ? .on : .off
    }

    private func rebuildCandidates(forceDiscovery: Bool) {
        guard let popup = candidatePopup, let addButton else {
            return
        }
        popup.removeAllItems()
        let existingIDs = Set((app.settings.appLinkTargets ?? []).map { $0.application.id })
        let references = candidateReferences(forceDiscovery: forceDiscovery).filter {
            !existingIDs.contains($0.id)
        }
        for reference in references {
            guard let resolution = app.routedApplicationResolver.resolve(reference) else {
                continue
            }
            popup.addItem(withTitle: reference.name)
            popup.lastItem?.representedObject = reference
            let icon = NSWorkspace.shared.icon(forFile: resolution.launchURL.path).copy() as? NSImage
            icon?.size = NSSize(width: 16, height: 16)
            popup.lastItem?.image = icon
        }
        let hasCandidates = popup.numberOfItems > 0
        if !hasCandidates {
            popup.addItem(withTitle: "No additional apps available")
        }
        popup.isEnabled = hasCandidates
        addButton.isEnabled = hasCandidates
    }

    private func candidateReferences(forceDiscovery: Bool) -> [RoutedApplicationReference] {
        let snapshot = app.switcherCoordinator.settingsAppSnapshotController.snapshot(
            forceRefresh: forceDiscovery
        )
        var resolutionsByKey: [String: RoutedApplicationResolution] = [:]
        let runningEntries = app.switcherCoordinator.assignmentRowsController
            .switcherAssignmentCandidateEntries(runningRecords: snapshot.runningRecords)
            .map(\.0)
        let configuredEntries = app.switcherCoordinator.assignmentRowsController
            .allConfiguredSwitcherEntries()
        for entry in runningEntries + configuredEntries {
            guard let resolution = app.routedApplicationResolver.resolve(entry) else {
                continue
            }
            var reference = resolution.reference
            reference.name = app.switcherCoordinator.appIdentityLookupController
                .switcherDisplayName(for: entry)
            resolutionsByKey[resolution.key] = RoutedApplicationResolution(
                reference: reference,
                launchURL: resolution.launchURL
            )
        }
        return resolutionsByKey.values.map(\.reference).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func rebuildTargets() {
        guard let stack = targetsStack else {
            return
        }
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let targets = app.settings.appLinkTargets ?? []
        if targets.isEmpty {
            let label = copyableLabel("No applications are allowed yet.")
            label.textColor = .secondaryLabelColor
            label.font = .systemFont(ofSize: 12)
            stack.addArrangedSubview(label)
            return
        }

        for target in targets {
            stack.addArrangedSubview(makeTargetRow(target))
        }
    }

    private func makeTargetRow(_ target: AppLinkTarget) -> NSView {
        let row = horizontalRow()
        if let resolution = app.routedApplicationResolver.resolve(target.application) {
            let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: resolution.launchURL.path))
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.widthAnchor.constraint(equalToConstant: 22).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 22).isActive = true
            row.addArrangedSubview(icon)
        }
        let label = copyableLabel(target.application.name)
        label.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
        row.addArrangedSubview(label)

        let copyButton = DesktopCollectionsButton()
        copyButton.identifier = NSUserInterfaceItemIdentifier(target.id.uuidString)
        copyButton.image = NSImage(
            systemSymbolName: "doc.on.doc",
            accessibilityDescription: "Copy Application Link"
        )
        copyButton.isBordered = false
        copyButton.target = self
        copyButton.action = #selector(copyTargetLink(_:))
        copyButton.toolTip = "Copy a link that opens \(target.application.name) in the active collection."
        row.addArrangedSubview(copyButton)

        let removeButton = DesktopCollectionsButton()
        removeButton.identifier = NSUserInterfaceItemIdentifier(target.id.uuidString)
        removeButton.image = NSImage(
            systemSymbolName: "xmark.circle.fill",
            accessibilityDescription: "Remove Application Link"
        )
        removeButton.contentTintColor = .systemRed
        removeButton.isBordered = false
        removeButton.target = self
        removeButton.action = #selector(removeTarget(_:))
        removeButton.toolTip = "Stop allowing links to target \(target.application.name)."
        row.addArrangedSubview(removeButton)
        return row
    }

    @objc private func addSelectedTarget(_ sender: Any?) {
        guard let reference = candidatePopup?.selectedItem?.representedObject as? RoutedApplicationReference else {
            return
        }
        _ = ApplicationLinkSettingsMutations.addTarget(
            for: reference,
            settings: &app.settings
        )
        app.saveSettings()
        refreshControls()
        app.settingsWindowCoordinator.scheduleSettingsTabLayout()
        app.setStatus("Allowed Desktop Collections links for \(reference.name).")
    }

    @objc private func copyTargetLink(_ sender: NSButton) {
        guard let rawID = sender.identifier?.rawValue,
              let routeID = UUID(uuidString: rawID) else {
            return
        }
        let link = "\(IncomingLinkPolicy.desktopCollectionsScheme)://open/\(routeID.uuidString)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        app.setStatus("Copied application link.")
    }

    @objc private func removeTarget(_ sender: NSButton) {
        guard let rawID = sender.identifier?.rawValue,
              let routeID = UUID(uuidString: rawID) else {
            return
        }
        ApplicationLinkSettingsMutations.removeTarget(id: routeID, settings: &app.settings)
        app.saveSettings()
        refreshControls()
        app.settingsWindowCoordinator.scheduleSettingsTabLayout()
        app.setStatus("Removed application link target.")
    }

    @objc private func refreshApps(_ sender: Any?) {
        app.switcherCoordinator.appIdentityCacheController.clearSwitcherAppIdentityCaches()
        refreshControls(forceDiscovery: true)
        app.setStatus("Application link candidates refreshed.")
    }

    @objc private func toggleSanitization(_ sender: NSSwitch) {
        guard sender.state == .off else {
            app.settings.sanitizeIncomingAppLinks = true
            app.saveSettings()
            app.setStatus("Incoming app-link sanitization enabled.")
            return
        }

        sender.state = .on
        let alert = NSAlert()
        alert.messageText = "Disable App-Link Sanitization?"
        alert.informativeText = "Extension-defined and undeclared URL payloads may trigger actions inside allowed applications. Desktop Collections will still reject unknown apps, commands, executables, raw arguments, and recursive links."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Disable Sanitization")
        alert.addButton(withTitle: "Cancel")
        guard let window = app.window else {
            return
        }
        alert.beginSheetModal(for: window) { [weak self, weak sender] response in
            guard let self else {
                return
            }
            let disabled = response == .alertFirstButtonReturn
            sender?.state = disabled ? .off : .on
            self.app.settings.sanitizeIncomingAppLinks = !disabled
            self.app.saveSettings()
            self.app.setStatus(disabled
                ? "Incoming app-link sanitization disabled."
                : "Incoming app-link sanitization remains enabled.")
        }
    }
}
