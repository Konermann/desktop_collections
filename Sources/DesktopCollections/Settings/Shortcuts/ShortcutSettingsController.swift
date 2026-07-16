import AppKit
import Foundation

final class ShortcutSettingsController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func setShortcut(_ shortcut: KeyboardShortcut, forPrevious: Bool) -> Bool {
        let kind: ShortcutKind = forPrevious ? .previous : .next
        do {
            try app.settingsService.setShortcut(shortcut, for: kind)
        } catch SettingsMutationError.duplicateShortcut {
            refreshShortcutFields()
            app.setStatus("Each shortcut must use a different key combination.", isError: true)
            return false
        } catch {
            refreshShortcutFields()
            app.setStatus("Could not set shortcut.", isError: true)
            return false
        }

        if forPrevious {
            app.setStatus("Previous shortcut set to \(shortcut.displayName).")
        } else {
            app.setStatus("Next shortcut set to \(shortcut.displayName).")
        }

        app.saveSettings()
        return true
    }

    func setShowShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        do {
            try app.settingsService.setShortcut(shortcut, for: .show)
        } catch SettingsMutationError.duplicateShortcut {
            refreshShortcutFields()
            app.setStatus("Each shortcut must use a different key combination.", isError: true)
            return false
        } catch {
            refreshShortcutFields()
            app.setStatus("Could not set shortcut.", isError: true)
            return false
        }

        app.saveSettings()
        app.setStatus("Show App shortcut set to \(shortcut.displayName).")
        return true
    }

    func setRestoreShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        do {
            try app.settingsService.setShortcut(shortcut, for: .restore)
        } catch SettingsMutationError.duplicateShortcut {
            refreshShortcutFields()
            app.setStatus("Each active shortcut must use a different key combination.", isError: true)
            return false
        } catch {
            refreshShortcutFields()
            app.setStatus("Could not set shortcut.", isError: true)
            return false
        }

        app.saveSettings()
        app.setStatus("Restore shortcut set to \(shortcut.displayName).")
        return true
    }

    func setWindowSwitcherShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        do {
            try app.settingsService.setShortcut(shortcut, for: .windowSwitcher)
        } catch SettingsMutationError.duplicateShortcut {
            refreshShortcutFields()
            app.setStatus("Each active shortcut must use a different key combination.", isError: true)
            return false
        } catch {
            refreshShortcutFields()
            app.setStatus("Could not set shortcut.", isError: true)
            return false
        }

        app.saveSettings()
        app.setStatus("Window Switcher shortcut set to \(shortcut.displayName).")
        return true
    }

    func activeShortcuts(excluding excludedShortcut: KeyboardShortcut) -> [KeyboardShortcut] {
        app.settingsService.activeShortcuts().filter { $0 != excludedShortcut }
    }

    func refreshShortcutFields() {
        guard app.settingsUI.previousShortcutField != nil,
              app.settingsUI.nextShortcutField != nil,
              app.settingsUI.showShortcutField != nil,
              app.settingsUI.restoreShortcutField != nil,
              app.settingsUI.windowSwitcherShortcutField != nil else {
            return
        }

        app.settingsUI.previousShortcutField.setShortcut(app.hotKeyCoordinator.currentPreviousShortcut)
        app.settingsUI.nextShortcutField.setShortcut(app.hotKeyCoordinator.currentNextShortcut)
        app.settingsUI.showShortcutField.setShortcut(app.hotKeyCoordinator.currentShowShortcut)
        app.settingsUI.restoreShortcutField.setShortcut(app.hotKeyCoordinator.currentRestoreShortcut)
        app.settingsUI.windowSwitcherShortcutField.setShortcut(app.hotKeyCoordinator.currentWindowSwitcherShortcut)
    }

    func makeShortcutsTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("Keyboard Shortcuts"))

        app.settingsUI.previousShortcutField = makeShortcutField(
            toolTip: "Set the shortcut that switches to the previous desktop collection."
        ) { [weak self] shortcut in
            self?.setShortcut(shortcut, forPrevious: true) ?? false
        }
        app.settingsUI.nextShortcutField = makeShortcutField(
            toolTip: "Set the shortcut that switches to the next desktop collection."
        ) { [weak self] shortcut in
            self?.setShortcut(shortcut, forPrevious: false) ?? false
        }
        app.settingsUI.restoreShortcutField = makeShortcutField(
            toolTip: "Set the shortcut that restores the active collection's desktop assignments."
        ) { [weak self] shortcut in
            self?.setRestoreShortcut(shortcut) ?? false
        }
        app.settingsUI.showShortcutField = makeShortcutField(
            toolTip: "Set the shortcut that shows or hides the Desktop Collections settings window."
        ) { [weak self] shortcut in
            self?.setShowShortcut(shortcut) ?? false
        }
        app.settingsUI.windowSwitcherShortcutField = makeShortcutField(
            toolTip: "Set the shortcut that opens the Desktop Collections app switcher."
        ) { [weak self] shortcut in
            self?.setWindowSwitcherShortcut(shortcut) ?? false
        }

        stack.addArrangedSubview(sectionTitle("Collection Navigation"))
        stack.addArrangedSubview(makeShortcutGrid([
            ("Previous Collection", "chevron.left.2", app.settingsUI.previousShortcutField),
            ("Next Collection", "chevron.right.2", app.settingsUI.nextShortcutField),
            ("Restore Desktops", "arrow.counterclockwise", app.settingsUI.restoreShortcutField)
        ]))
        stack.addArrangedSubview(makeDirectCollectionShortcutRow())

        stack.addArrangedSubview(sectionTitle("Desktop Collections"))
        stack.addArrangedSubview(makeShortcutGrid([
            ("Show Settings", "gearshape", app.settingsUI.showShortcutField),
            ("App Switcher", "rectangle.stack", app.settingsUI.windowSwitcherShortcutField)
        ]))

        refreshShortcutFields()
        return makeTabContainer(stack)
    }

    private func makeShortcutField(
        toolTip: String,
        onChange: @escaping (KeyboardShortcut) -> Bool
    ) -> ShortcutField {
        let field = shortcutField()
        field.toolTip = toolTip
        field.onBeginRecording = { [weak self] in
            self?.app.hotKeyCoordinator.unregisterHotKeys()
        }
        field.onEndRecording = { [weak self] in
            self?.app.hotKeyCoordinator.registerHotKeys()
            self?.refreshShortcutFields()
        }
        field.onShortcutChanged = onChange
        return field
    }

    private func makeShortcutGrid(
        _ definitions: [(title: String, symbol: String, field: ShortcutField)]
    ) -> NSGridView {
        let nameColumnWidth: CGFloat = 250
        let fieldColumnWidth: CGFloat = 220
        let columnSpacing: CGFloat = 24
        let grid = NSGridView()
        grid.rowSpacing = 12
        grid.columnSpacing = columnSpacing
        grid.xPlacement = .leading
        grid.yPlacement = .center

        for definition in definitions {
            grid.addRow(with: [
                shortcutNameView(title: definition.title, symbol: definition.symbol),
                definition.field
            ])
        }
        grid.column(at: 0).xPlacement = .leading
        grid.column(at: 1).xPlacement = .leading
        grid.widthAnchor.constraint(
            equalToConstant: nameColumnWidth + columnSpacing + fieldColumnWidth
        ).isActive = true
        grid.setContentHuggingPriority(.required, for: .horizontal)
        grid.setContentCompressionResistancePriority(.required, for: .horizontal)
        return grid
    }

    private func makeDirectCollectionShortcutRow() -> NSView {
        let toolTip = "Open Collections 1 through 9 with the matching number. Use 0 for Collection 10."
        let row = horizontalRow()
        row.spacing = 24

        let nameView = shortcutNameView(title: "Direct Collection 1...10", symbol: "number")
        nameView.widthAnchor.constraint(equalToConstant: 250).isActive = true
        nameView.toolTip = toolTip

        let shortcut = copyableLabel("Control+Option+1...0")
        shortcut.alignment = .center
        shortcut.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
        shortcut.isBordered = true
        shortcut.drawsBackground = true
        shortcut.bezelStyle = .roundedBezel
        shortcut.widthAnchor.constraint(equalToConstant: 220).isActive = true
        shortcut.toolTip = toolTip

        row.addArrangedSubview(nameView)
        row.addArrangedSubview(shortcut)
        return row
    }

    private func shortcutNameView(title: String, symbol: String) -> NSView {
        let row = horizontalRow()
        let imageView = NSImageView()
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        imageView.image = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: title
        )?.withSymbolConfiguration(configuration)
        imageView.contentTintColor = .secondaryLabelColor
        imageView.widthAnchor.constraint(equalToConstant: 22).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: 22).isActive = true

        let label = copyableLabel(title)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.widthAnchor.constraint(equalToConstant: 220).isActive = true
        row.addArrangedSubview(imageView)
        row.addArrangedSubview(label)
        return row
    }
}
