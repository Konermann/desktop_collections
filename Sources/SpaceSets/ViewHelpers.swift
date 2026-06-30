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

extension AppDelegate {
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
    collectionTableView.reloadData()
}

func renameCollection(from field: NSTextField) {
    let row = field.tag
    guard settings.configurations.indices.contains(row) else {
        spacesetsDebugLog("renameCollection invalid row=\(row)", category: "Collections")
        reloadCollectionTable()
        return
    }

    let trimmedName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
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

    settings.configurations[row].name = trimmedName
    settings.selectedConfigurationID = settings.configurations[row].id
    store.save(settings)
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

    for (displayID, field) in desktopFields {
        if let value = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) {
            settings.configurations[index].assignments[displayID] = value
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
            return "\(display.name): Desktop \(desktopNumber)"
        }
        .joined(separator: "\n")
}

func setStatus(_ message: String, isError: Bool = false) {
    statusLabel.stringValue = message
    statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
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
    scrollView.translatesAutoresizingMaskIntoConstraints = false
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

func shortcutField() -> ShortcutField {
    let field = ShortcutField(frame: .zero)
    field.widthAnchor.constraint(equalToConstant: 190).isActive = true
    return field
}
}
