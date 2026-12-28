import AppKit

extension NSControl {
    /// What VoiceOver calls it. VoiceOver asks the cell, which does not get the label of its control.
    func setSpokenName(_ name: String) {
        cell?.setAccessibilityLabel(name)
    }
}
