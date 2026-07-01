import AppKit
import Foundation

extension AppCoordinator {
func makeShortcutsTab() -> NSView {
    let stack = makeTabStack()
    stack.addArrangedSubview(sectionTitle("Shortcuts"))
    stack.addArrangedSubview(makeShortcutSection())
    return makeTabContainer(stack)
}

func makeShortcutSection() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7

    let previousRow = horizontalRow()
    settingsUI.previousShortcutField = shortcutField()
    settingsUI.previousShortcutField.toolTip = "Click, then press the shortcut that should switch to the previous collection."
    settingsUI.previousShortcutField.onBeginRecording = { [weak self] in
        self?.hotKeyCoordinator.unregisterHotKeys()
    }
    settingsUI.previousShortcutField.onEndRecording = { [weak self] in
        self?.hotKeyCoordinator.registerHotKeys()
        self?.refreshShortcutFields()
    }
    settingsUI.previousShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setShortcut(shortcut, forPrevious: true) ?? false
    }
    previousRow.addArrangedSubview(formLabel("Previous"))
    previousRow.addArrangedSubview(settingsUI.previousShortcutField)
    stack.addArrangedSubview(previousRow)

    let nextRow = horizontalRow()
    settingsUI.nextShortcutField = shortcutField()
    settingsUI.nextShortcutField.toolTip = "Click, then press the shortcut that should switch to the next collection."
    settingsUI.nextShortcutField.onBeginRecording = { [weak self] in
        self?.hotKeyCoordinator.unregisterHotKeys()
    }
    settingsUI.nextShortcutField.onEndRecording = { [weak self] in
        self?.hotKeyCoordinator.registerHotKeys()
        self?.refreshShortcutFields()
    }
    settingsUI.nextShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setShortcut(shortcut, forPrevious: false) ?? false
    }
    nextRow.addArrangedSubview(formLabel("Next"))
    nextRow.addArrangedSubview(settingsUI.nextShortcutField)
    stack.addArrangedSubview(nextRow)

    let showRow = horizontalRow()
    settingsUI.showShortcutField = shortcutField()
    settingsUI.showShortcutField.toolTip = "Click, then press the shortcut that should show or hide the SpaceSets window."
    settingsUI.showShortcutField.onBeginRecording = { [weak self] in
        self?.hotKeyCoordinator.unregisterHotKeys()
    }
    settingsUI.showShortcutField.onEndRecording = { [weak self] in
        self?.hotKeyCoordinator.registerHotKeys()
        self?.refreshShortcutFields()
    }
    settingsUI.showShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setShowShortcut(shortcut) ?? false
    }
    showRow.addArrangedSubview(formLabel("Show App"))
    showRow.addArrangedSubview(settingsUI.showShortcutField)
    stack.addArrangedSubview(showRow)

    let restoreRow = horizontalRow()
    settingsUI.restoreShortcutField = shortcutField()
    settingsUI.restoreShortcutField.toolTip = "Click, then press the shortcut that should restore the selected collection's assigned desktops."
    settingsUI.restoreShortcutField.onBeginRecording = { [weak self] in
        self?.hotKeyCoordinator.unregisterHotKeys()
    }
    settingsUI.restoreShortcutField.onEndRecording = { [weak self] in
        self?.hotKeyCoordinator.registerHotKeys()
        self?.refreshShortcutFields()
    }
    settingsUI.restoreShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setRestoreShortcut(shortcut) ?? false
    }
    restoreRow.addArrangedSubview(formLabel("Restore"))
    restoreRow.addArrangedSubview(settingsUI.restoreShortcutField)
    stack.addArrangedSubview(restoreRow)

    let switcherRow = horizontalRow()
    settingsUI.windowSwitcherShortcutField = shortcutField()
    settingsUI.windowSwitcherShortcutField.toolTip = "Click, then press the shortcut that should open the SpaceSets window switcher."
    settingsUI.windowSwitcherShortcutField.onBeginRecording = { [weak self] in
        self?.hotKeyCoordinator.unregisterHotKeys()
    }
    settingsUI.windowSwitcherShortcutField.onEndRecording = { [weak self] in
        self?.hotKeyCoordinator.registerHotKeys()
        self?.refreshShortcutFields()
    }
    settingsUI.windowSwitcherShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setWindowSwitcherShortcut(shortcut) ?? false
    }
    switcherRow.addArrangedSubview(formLabel("Switcher"))
    switcherRow.addArrangedSubview(settingsUI.windowSwitcherShortcutField)
    stack.addArrangedSubview(switcherRow)

    let nativeRow = horizontalRow()
    settingsUI.nativeCommandTabShortcutField = shortcutField()
    settingsUI.nativeCommandTabShortcutField.toolTip = "Stored for a future native Cmd+Tab replacement. This shortcut is configurable but not active yet."
    settingsUI.nativeCommandTabShortcutField.onBeginRecording = { [weak self] in
        self?.hotKeyCoordinator.unregisterHotKeys()
    }
    settingsUI.nativeCommandTabShortcutField.onEndRecording = { [weak self] in
        self?.hotKeyCoordinator.registerHotKeys()
        self?.refreshShortcutFields()
    }
    settingsUI.nativeCommandTabShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setNativeCommandTabShortcut(shortcut) ?? false
    }
    nativeRow.addArrangedSubview(formLabel("Old Cmd+Tab"))
    nativeRow.addArrangedSubview(settingsUI.nativeCommandTabShortcutField)
    stack.addArrangedSubview(nativeRow)

    return stack
}
}
