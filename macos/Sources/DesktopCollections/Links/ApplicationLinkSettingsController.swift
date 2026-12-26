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
            title: "Links to Apps",
            description: "Copy a link to an app into your notes or scripts. It opens the app in the collection that you are in. Only apps in this list can be opened.",
            to: rootStack,
            content: addApplicationLinkControls
        )
        addSettingsGroup(
            title: "Safety",
            description: "Links can never run commands.",
            to: rootStack,
            content: addSecurityControls
        )
    }

    func refreshControls() {
        sanitizerSwitch?.state = (app.settings.sanitizeIncomingAppLinks ?? true) ? .on : .off
        rebuildCandidates()
        rebuildTargets()
    }

    private func addApplicationLinkControls(to stack: NSStackView) {
        let pickerRow = horizontalRow()
        let candidatePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        candidatePopup.widthAnchor.constraint(equalToConstant: 360).isActive = true
        candidatePopup.toolTip = "Running apps and the apps of your collections."
        self.candidatePopup = candidatePopup
        pickerRow.addArrangedSubview(candidatePopup)

        let addButton = NSButton(
            title: "Add",
            target: self,
            action: #selector(addSelectedTarget(_:))
        )
        addButton.bezelStyle = .rounded
        addButton.toolTip = "Let links open this app."
        self.addButton = addButton
        pickerRow.addArrangedSubview(addButton)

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
            "Check Links to Editors and Apps",
            switchControl: sanitizerSwitch,
            toolTip: "On by default. Asks before a link reaches an extension of your editor, and refuses addresses that an app does not know."
        ))
        sanitizerSwitch.state = (app.settings.sanitizeIncomingAppLinks ?? true) ? .on : .off
    }

    private func rebuildCandidates() {
        guard let popup = candidatePopup, let addButton else {
            return
        }
        popup.removeAllItems()
        let existingIDs = Set((app.settings.appLinkTargets ?? []).map { $0.application.id })
        let references = candidateReferences().filter {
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
            popup.addItem(withTitle: "No More Apps")
        }
        popup.isEnabled = hasCandidates
        addButton.isEnabled = hasCandidates
    }

    private func candidateReferences() -> [RoutedApplicationReference] {
        let snapshot = app.switcherCoordinator.settingsAppSnapshotController.snapshot()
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
            let label = copyableLabel("No apps yet.")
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
            accessibilityDescription: "Copy Link"
        )
        copyButton.isBordered = false
        copyButton.target = self
        copyButton.action = #selector(copyTargetLink(_:))
        copyButton.toolTip = "Copy the link to \(target.application.name)."
        row.addArrangedSubview(copyButton)

        let removeButton = DesktopCollectionsButton()
        removeButton.identifier = NSUserInterfaceItemIdentifier(target.id.uuidString)
        removeButton.image = NSImage(
            systemSymbolName: "xmark.circle.fill",
            accessibilityDescription: "Remove App"
        )
        removeButton.contentTintColor = .systemRed
        removeButton.isBordered = false
        removeButton.target = self
        removeButton.action = #selector(removeTarget(_:))
        removeButton.toolTip = "Links can no longer open \(target.application.name)."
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
        app.setStatus("Links can open \(reference.name) now.")
    }

    @objc private func copyTargetLink(_ sender: NSButton) {
        guard let rawID = sender.identifier?.rawValue,
              let routeID = UUID(uuidString: rawID) else {
            return
        }
        let link = "\(IncomingLinkPolicy.desktopCollectionsScheme)://open/\(routeID.uuidString)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        app.setStatus("Link copied.")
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
        app.setStatus("App removed. Its links no longer work.")
    }

    @objc private func toggleSanitization(_ sender: NSSwitch) {
        guard sender.state == .off else {
            app.settings.sanitizeIncomingAppLinks = true
            app.saveSettings()
            app.setStatus("Links to editors and apps are checked.")
            return
        }

        sender.state = .on
        let alert = NSAlert()
        alert.messageText = "Stop checking links?"
        alert.informativeText = "Links from websites and messages could then start actions in your editor and in the apps of this list, without asking you. Commands and other apps stay blocked."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Stop Checking")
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
                ? "Links to editors and apps are no longer checked."
                : "Links to editors and apps are still checked.")
        }
    }
}
