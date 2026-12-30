import Foundation

extension [String] {
    /// "Work", "Work and Study" or "Work, Study and Home".
    var listed: String {
        guard let last, count > 1 else {
            return first ?? ""
        }
        return "\(dropLast().joined(separator: ", ")) and \(last)"
    }
}
