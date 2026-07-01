import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

final class SpaceSetsButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        spacesetsDebugLog("button mouseDown title=\(title) frame=\(NSStringFromRect(frame))", category: "UI")
        super.mouseDown(with: event)
    }
}

extension AppCoordinator {
final class TabDocumentView: NSView {
    weak var contentStack: NSStackView?

    override var isFlipped: Bool {
        true
    }

    func preferredHeight(for width: CGFloat) -> CGFloat {
        let availableWidth = max(width - 32, 1)
        contentStack?.frame.size.width = availableWidth
        contentStack?.layoutSubtreeIfNeeded()
        return ceil((contentStack?.fittingSize.height ?? 0) + 32)
    }
}

final class TabScrollView: NSScrollView {
    override func layout() {
        super.layout()
        relayoutDocument()
    }

    func relayoutDocument() {
        guard let document = documentView as? TabDocumentView else {
            return
        }

        let width = max(contentView.bounds.width, 1)
        let height = max(contentView.bounds.height, document.preferredHeight(for: width))
        document.frame = NSRect(x: 0, y: 0, width: width, height: height)
        document.layoutSubtreeIfNeeded()
        document.needsDisplay = true
        contentView.needsDisplay = true
        needsDisplay = true
    }
}

func reloadCollectionTable() {
    guard settingsUI.collections.tableView != nil else {
        return
    }
    settingsUI.collections.tableView.reloadData()
}

func renameCollection(from field: NSTextField) {
    let row = field.tag
    guard settings.configurations.indices.contains(row) else {
        spacesetsDebugLog("renameCollection invalid row=\(row)", category: "Collections")
        reloadCollectionTable()
        return
    }

    let requestedName = field.stringValue
    let trimmedName = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
    let currentName = settings.configurations[row].name
    spacesetsDebugLog("renameCollection row=\(row) current=\(currentName) new=\(trimmedName)", category: "Collections")
    guard !trimmedName.isEmpty else {
        reloadCollectionTable()
        setStatus("Collection names cannot be empty.", isError: true)
        return
    }
    guard trimmedName != currentName else {
        reloadCollectionTable()
        return
    }

    do {
        _ = try settingsService.renameConfiguration(at: row, to: requestedName)
    } catch {
        reloadCollectionTable()
        setStatus("Could not rename collection.", isError: true)
        return
    }
    saveSettings()
    reloadCollectionTable()
    setStatus("Renamed collection.")
}

func commitEditing() {
    window?.makeFirstResponder(nil)
}

func saveFieldsIntoSelectedConfiguration() {
    guard let index = selectedConfigurationIndex else {
        return
    }

    for (displayID, field) in settingsUI.collections.desktopFields {
        if let value = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) {
            try? settingsService.updateDesktopAssignment(
                configurationIndex: index,
                displayID: displayID,
                desktopNumber: value
            )
        }
    }
}

func desktopSummary(for configuration: DesktopConfiguration) -> String {
    displays
        .compactMap { configuration.assignments[$0.id] }
        .map(String.init)
        .joined(separator: "+")
}

func fullDesktopSummary(for configuration: DesktopConfiguration) -> String {
    displays
        .map { display in
            let desktopNumber = configuration.assignments[display.id] ?? 1
            return "\(monitorLabel(for: display)) (\(display.name)): Desktop \(desktopNumber)"
        }
        .joined(separator: "\n")
}

func monitorLabel(for display: DisplayInfo) -> String {
    guard let index = displays.firstIndex(where: { $0.id == display.id }) else {
        return "M?"
    }
    return monitorLabel(forDisplayAt: index)
}

func monitorLabel(forDisplayAt index: Int) -> String {
    "M\(index + 1)"
}

func monitorLabel(for screen: NSScreen) -> String {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    guard let targetID = (screen.deviceDescription[key] as? NSNumber)?.uint32Value,
          let index = NSScreen.screens.firstIndex(where: { candidate in
              (candidate.deviceDescription[key] as? NSNumber)?.uint32Value == targetID
          }) else {
        return "M?"
    }
    return monitorLabel(forDisplayAt: index)
}

func monitorNumberBadge(_ number: Int) -> NSTextField {
    let badge = NSTextField(labelWithString: String(number))
    badge.alignment = .center
    badge.font = .boldSystemFont(ofSize: 9)
    badge.textColor = .white
    badge.wantsLayer = true
    badge.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
    badge.layer?.cornerRadius = 7
    badge.translatesAutoresizingMaskIntoConstraints = false
    badge.widthAnchor.constraint(equalToConstant: 14).isActive = true
    badge.heightAnchor.constraint(equalToConstant: 14).isActive = true
    return badge
}

func monitorLabelView(for display: DisplayInfo, index: Int) -> NSView {
    let container = NSView()
    container.translatesAutoresizingMaskIntoConstraints = false
    container.toolTip = display.name

    let badge = monitorNumberBadge(index + 1)
    container.addSubview(badge)

    let label = copyableLabel(monitorLabel(forDisplayAt: index))
    label.font = .systemFont(ofSize: 13, weight: .semibold)
    label.toolTip = display.name
    label.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(label)

    NSLayoutConstraint.activate([
        container.widthAnchor.constraint(equalToConstant: 92),
        container.heightAnchor.constraint(equalToConstant: 26),
        badge.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        badge.topAnchor.constraint(equalTo: container.topAnchor),
        label.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 7),
        label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        label.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor)
    ])

    return container
}

func setStatus(_ message: String, isError: Bool = false) {
    settingsUI.settingsWindowController.model.setStatus(message, isError: isError)
    if settingsUI.statusLabel != nil {
        settingsUI.statusLabel.stringValue = message
        settingsUI.statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
    }

    spacesetsDebugLog("\(isError ? "error" : "status"): \(message)", category: "Status")
}

func copyableLabel(_ title: String) -> NSTextField {
    let label = NSTextField(labelWithString: title)
    label.isSelectable = true
    return label
}

func sectionTitle(_ title: String) -> NSTextField {
    let label = copyableLabel(title)
    label.font = .boldSystemFont(ofSize: 15)
    return label
}

func makeTabStack() -> NSStackView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 12
    stack.translatesAutoresizingMaskIntoConstraints = false
    return stack
}

func makeTabContainer(_ stack: NSStackView) -> NSView {
    let scrollView = TabScrollView()
    scrollView.autoresizingMask = [.width, .height]
    scrollView.borderType = .noBorder
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true

    let container = TabDocumentView()
    container.contentStack = stack
    scrollView.documentView = container

    container.addSubview(stack)

    NSLayoutConstraint.activate([
        stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
        stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
        stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16)
    ])

    scrollView.relayoutDocument()
    return scrollView
}

func formLabel(_ title: String) -> NSTextField {
    let label = copyableLabel(title)
    label.alignment = .right
    label.widthAnchor.constraint(equalToConstant: 96).isActive = true
    return label
}

func horizontalRow() -> NSStackView {
    let row = NSStackView()
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 8
    return row
}

func settingsSwitch(target: AnyObject? = nil, action: Selector? = nil) -> NSSwitch {
    let control = NSSwitch(frame: .zero)
    control.target = target
    control.action = action
    control.setContentHuggingPriority(.required, for: .horizontal)
    control.setContentCompressionResistancePriority(.required, for: .horizontal)
    return control
}

func switchRow(_ title: String, switchControl: NSSwitch, toolTip: String? = nil) -> NSStackView {
    let row = horizontalRow()
    let label = copyableLabel(title)
    label.toolTip = toolTip
    switchControl.toolTip = toolTip
    row.addArrangedSubview(switchControl)
    row.addArrangedSubview(label)
    return row
}

func shortcutField() -> ShortcutField {
    let field = ShortcutField(frame: .zero)
    field.widthAnchor.constraint(equalToConstant: 190).isActive = true
    return field
}
}
