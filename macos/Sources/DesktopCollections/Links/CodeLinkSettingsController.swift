import AppKit
import Foundation

final class CodeLinkSettingsController: NSObject {
    private static let automaticEditorKey = "__desktopcollections_automatic_code_editor__"

    private unowned let app: AppCoordinator
    private weak var enabledSwitch: NSSwitch?
    private weak var statusLabel: NSTextField?
    private weak var collectionOverridesStack: NSStackView?
    private var referencesByCollection: [UUID: [String: RoutedApplicationReference]] = [:]

    init(app: AppCoordinator) {
        self.app = app
    }

    func addCodeSettingsGroup(to rootStack: NSStackView) {
        addSettingsGroup(
            title: "VS Code Links",
            description: "Route vscode:// links to the VS Code, VSCodium, or Cursor variant selected for the active collection.",
            to: rootStack,
            content: addControls
        )
    }

    func refreshControls() {
        refreshRoutingState()
        rebuildCollectionOverrides()
    }

    func refreshRoutingState() {
        let state = app.codeLinkRoutingController.controlState()
        let switchState: NSControl.StateValue = state.isActive ? .on : .off
        if enabledSwitch?.state != switchState {
            enabledSwitch?.state = switchState
        }
        statusLabel?.stringValue = state.statusText
    }

    private func addControls(to stack: NSStackView) {
        let enabledSwitch = settingsSwitch(target: self, action: #selector(toggleRouting(_:)))
        self.enabledSwitch = enabledSwitch
        stack.addArrangedSubview(switchRow(
            "Route VS Code Links by Collection",
            switchControl: enabledSwitch,
            toolTip: "Make Desktop Collections the vscode:// handler and select a compatible editor using the active collection."
        ))

        let statusLabel = copyableLabel("")
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 3
        statusLabel.lineBreakMode = .byWordWrapping
        self.statusLabel = statusLabel
        stack.addArrangedSubview(statusLabel)

        let header = horizontalRow()
        let title = copyableLabel("Collection Editors")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        header.addArrangedSubview(title)
        let refreshButton = NSButton(
            title: "Refresh Editors",
            target: self,
            action: #selector(refreshEditors(_:))
        )
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "Rescan installed VS Code, VSCodium, Cursor, and Parall apps."
        header.addArrangedSubview(refreshButton)
        stack.addArrangedSubview(header)

        let overridesStack = intrinsicHeightVerticalStack(spacing: 8)
        collectionOverridesStack = overridesStack
        stack.addArrangedSubview(overridesStack)
        refreshControls()
    }

    private func rebuildCollectionOverrides() {
        guard let stack = collectionOverridesStack else {
            return
        }
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        referencesByCollection.removeAll()

        for configuration in app.settings.configurations {
            stack.addArrangedSubview(makeCollectionRow(configuration))
        }
    }

    private func makeCollectionRow(_ configuration: DesktopConfiguration) -> NSView {
        let row = horizontalRow()
        let label = copyableLabel(configuration.name)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 180).isActive = true
        row.addArrangedSubview(label)

        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.identifier = NSUserInterfaceItemIdentifier(configuration.id.uuidString)
        popup.widthAnchor.constraint(equalToConstant: 360).isActive = true
        popup.target = self
        popup.action = #selector(changeCollectionEditor(_:))
        popup.toolTip = "Choose an exact compatible editor for \(configuration.name), or use automatic assignment-based routing."
        popup.addItem(withTitle: "Automatic")
        popup.lastItem?.representedObject = Self.automaticEditorKey

        var referencesByKey: [String: RoutedApplicationReference] = [:]
        let editors = app.codeLinkRoutingController.resolver.availableEditors(for: configuration)
        if !editors.isEmpty {
            popup.menu?.addItem(.separator())
        }
        for editor in editors {
            let key = popupKey(editor.reference)
            referencesByKey[key] = editor.reference
            popup.addItem(withTitle: editor.reference.name)
            popup.lastItem?.representedObject = key
            let icon = NSWorkspace.shared.icon(forFile: editor.launchURL.path).copy() as? NSImage
            icon?.size = NSSize(width: 16, height: 16)
            popup.lastItem?.image = icon
        }
        referencesByCollection[configuration.id] = referencesByKey

        if let explicit = configuration.preferredCodeEditor {
            let key = popupKey(explicit)
            if referencesByKey[key] == nil {
                referencesByCollection[configuration.id]?[key] = explicit
                popup.addItem(withTitle: "Missing: \(explicit.name)")
                popup.lastItem?.representedObject = key
            }
            selectItem(representedBy: key, in: popup)
        } else {
            selectItem(representedBy: Self.automaticEditorKey, in: popup)
        }

        row.addArrangedSubview(popup)
        return row
    }

    @objc private func toggleRouting(_ sender: NSSwitch) {
        guard app.codeLinkRoutingController.controlState().canChange else {
            refreshRoutingState()
            return
        }
        app.codeLinkRoutingController.setRoutingEnabled(sender.state == .on)
    }

    @objc private func changeCollectionEditor(_ sender: NSPopUpButton) {
        guard let rawID = sender.identifier?.rawValue,
              let configurationID = UUID(uuidString: rawID),
              let index = app.settings.configurations.firstIndex(where: { $0.id == configurationID }),
              let key = sender.selectedItem?.representedObject as? String else {
            return
        }
        let editor = key == Self.automaticEditorKey ? nil : referencesByCollection[configurationID]?[key]
        do {
            try ApplicationLinkSettingsMutations.setPreferredCodeEditor(
                editor,
                configurationIndex: index,
                settings: &app.settings
            )
            app.saveSettings()
            refreshControls()
            app.setStatus(editor.map {
                "\($0.name) will open VS Code links for \(app.settings.configurations[index].name)."
            } ?? "\(app.settings.configurations[index].name) now uses automatic VS Code routing.")
        } catch {
            app.setStatus("Could not update the collection editor.", isError: true)
        }
    }

    @objc private func refreshEditors(_ sender: Any?) {
        app.switcherCoordinator.appIdentityCacheController.clearSwitcherAppIdentityCaches()
        refreshControls()
        app.setStatus("VS Code app list refreshed.")
    }

    private func popupKey(_ reference: RoutedApplicationReference) -> String {
        reference.bundlePath?.lowercased() ?? reference.id.lowercased()
    }

    private func selectItem(representedBy key: String, in popup: NSPopUpButton) {
        if let item = popup.itemArray.first(where: { ($0.representedObject as? String) == key }) {
            popup.select(item)
        }
    }
}
