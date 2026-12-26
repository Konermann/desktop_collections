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
            description: "Links to files and folders open in VS Code, VSCodium or Cursor, depending on the collection that you are in.",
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
            "Open VS Code Links in the Editor of the Collection",
            switchControl: enabledSwitch,
            toolTip: "Makes Desktop Collections the app for vscode:// links. It passes each link on to an editor of your collection."
        ))

        let statusLabel = copyableLabel("")
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 3
        statusLabel.lineBreakMode = .byWordWrapping
        self.statusLabel = statusLabel
        stack.addArrangedSubview(statusLabel)

        let title = copyableLabel("Editor of Each Collection")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        stack.addArrangedSubview(title)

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
        popup.toolTip = "Automatic uses an editor of \(configuration.name). Choose one if there are several."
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

    private func popupKey(_ reference: RoutedApplicationReference) -> String {
        reference.bundlePath?.lowercased() ?? reference.id.lowercased()
    }

    private func selectItem(representedBy key: String, in popup: NSPopUpButton) {
        if let item = popup.itemArray.first(where: { ($0.representedObject as? String) == key }) {
            popup.select(item)
        }
    }
}
