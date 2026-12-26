import SwiftUI

/// Text in a field that may not be saved yet.
struct TextDraft: Equatable {
    var text: String
    private var saved: String

    init(_ saved: String) {
        text = saved
        self.saved = saved
    }

    /// What the user typed, or nil if nobody changed anything.
    var edited: String? {
        text == saved ? nil : text
    }

    /// Takes over a newer value from the settings, unless the user is changing the text.
    mutating func update(saved newValue: String) {
        if edited == nil {
            text = newValue
        }
        saved = newValue
    }
}

/// Saves when the user presses Return, goes somewhere else, or the field goes away. Esc keeps the old text.
///
/// SwiftUI has its own text field, but does not always give the keyboard to one that has just appeared.
struct SavedTextField: NSViewRepresentable {
    let title: String
    let placeholder: String
    let value: String
    let save: (String) -> Void
    /// For a field that is only there while somebody types into it.
    var endEditing: (() -> Void)?

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: value)
        field.placeholderString = placeholder
        field.bezelStyle = .roundedBezel
        field.usesSingleLineMode = true
        field.setAccessibilityLabel(title)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.view = self
        coordinator.draft.update(saved: value)
        if field.stringValue != coordinator.draft.text {
            field.stringValue = coordinator.draft.text
        }
        // Not in makeNSView: SwiftUI may keep the field and show it again later.
        if endEditing != nil, field.currentEditor() == nil {
            DispatchQueue.main.async { [weak field] in
                field?.window?.makeFirstResponder(field)
            }
        }
    }

    static func dismantleNSView(_ field: NSTextField, coordinator: Coordinator) {
        coordinator.commit()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        fileprivate var view: SavedTextField
        fileprivate var draft: TextDraft

        fileprivate init(_ view: SavedTextField) {
            self.view = view
            draft = TextDraft(view.value)
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField {
                draft.text = field.stringValue
            }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            commit()
            view.endEditing?()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)):
                break
            case #selector(NSResponder.cancelOperation(_:)):
                draft = TextDraft(view.value)
                control.stringValue = view.value
            default:
                return false
            }
            control.window?.makeFirstResponder(nil)
            return true
        }

        fileprivate func commit() {
            if let edited = draft.edited {
                draft = TextDraft(edited)
                view.save(edited)
            }
        }
    }
}
