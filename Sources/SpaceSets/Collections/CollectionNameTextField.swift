import AppKit
import Foundation

final class CollectionNameTextField: NSTextField {
    var onSelectRow: ((Int) -> Void)?
    var onEditRow: ((Int) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if NSEvent.pressedMouseButtons != 0 {
            spacesetsDebugLog(
                "collection name hitTest tag=\(tag) point=\(NSStringFromPoint(point)) bounds=\(NSStringFromRect(bounds))",
                category: "Collections"
            )
        }
        return bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        spacesetsDebugLog(
            "collection name mouseDown tag=\(tag) editable=\(isEditable) clickCount=\(event.clickCount) firstResponder=\(window?.firstResponder === self)",
            category: "Collections"
        )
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
