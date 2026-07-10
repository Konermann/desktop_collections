import AppKit
import Foundation

final class CollectionNameTextField: NSTextField {
    var onSelectRow: ((Int) -> Void)?
    var onEditRow: ((Int) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        return bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        if isEditable {
            super.mouseDown(with: event)
            return
        }

        if event.clickCount >= 2 || window?.firstResponder !== self {
            onEditRow?(tag)
        } else {
            onSelectRow?(tag)
        }
    }
}
