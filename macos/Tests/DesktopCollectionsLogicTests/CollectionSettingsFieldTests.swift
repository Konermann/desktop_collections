import AppKit

/// Lives as long as the tests, like the real one, because its parts refer to it without keeping it alive.
private let app = AppCoordinator()

/// Types into the real settings tab, in a window that is never shown.
func testOnlyTheEditedDesktopFieldIsSaved() throws {
    _ = NSApplication.shared
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1, "right": 4])
    let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2, "right": 5])
    app.displays = [display("left"), display("right")]
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work, study])
    app.window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: .titled, backing: .buffered, defer: true)
    app.window.isReleasedWhenClosed = false
    app.window.contentView = app.collectionsTabController.makeCollectionsTab()
    app.collectionsController.refreshCollectionsTabControls()

    // The fields still show Work, but a shortcut has selected Study in the meantime.
    try app.settingsService.selectConfiguration(id: study.id)
    app.collectionsController.refreshAll()
    app.collectionsController.commitEditing()
    try expect(
        app.settings.configurations.map(\.assignments) == [work.assignments, study.assignments],
        "fields nobody edited must not be saved"
    )

    try type("7", into: app.settingsUI.collections.desktopFields["left"])
    try app.settingsService.updateDesktopAssignment(configurationIndex: 0, displayID: "right", desktopNumber: 6)
    app.collectionsController.commitEditing()
    try expect(
        app.settings.configurations[0].assignments == ["left": 7, "right": 6],
        "the edited field belongs to the collection it was made for, and keeps newer values of others"
    )
    try expect(app.settings.configurations[1].assignments == study.assignments, "Study must stay as it is")

    // Saving has shown the selected collection again.
    try type("3", into: app.settingsUI.collections.desktopFields["right"])
    app.collectionsController.rebuildMonitorRows()
    try expect(
        app.settings.configurations[1].assignments == ["left": 2, "right": 3],
        "refreshing the settings must save an unfinished edit first"
    )
    try expect(
        app.settingsUI.collections.monitorStack.arrangedSubviews.count == 2,
        "every display must be listed once"
    )

    try type("Desk", into: app.settingsUI.collections.desktopNameFields["right"])
    app.collectionsController.commitEditing()
    try expect(app.settings.desktopNames == ["3": "Desk"], "the name belongs to the desktop shown next to it")
}

private func type(_ text: String, into field: NSTextField?) throws {
    let field = try require(field, "expected a field in the settings")
    try expect(app.window.makeFirstResponder(field), "the field must accept the focus")
    let editor = try require(field.currentEditor() as? NSTextView, "expected a text editor")
    editor.insertText(text, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
}
