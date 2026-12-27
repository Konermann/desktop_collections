import AppKit

/// What the Collections page asks before it changes something that is hard to bring back.
struct CollectionQuestion: Equatable {
    var title: String
    var text: String
    /// The first one is the default.
    var answers: [String]
    var isWarning = true

    static func addDesktop(displayCount: Int) -> CollectionQuestion {
        let place = displayCount > 1 ? " on each display" : ""
        return CollectionQuestion(
            title: "Add a desktop for this collection?",
            text: "Every collection can have a desktop of its own\(place). The app then adds one for each new collection, turns on the macOS shortcut that switches to it, and removes it together with the collection. You can change this under Desktops.",
            answers: ["Add Desktop", "I Manage Desktops Myself"],
            isWarning: false
        )
    }

    static func remove(_ name: String, desktopCount: Int) -> CollectionQuestion {
        let desktops = switch desktopCount {
        case 0: ""
        case 1: " Its desktop goes too, and the windows on it move to another one."
        default: " Its desktops go too, and the windows on them move to other ones."
        }
        return CollectionQuestion(
            title: "Remove \(name)?",
            text: "Its apps stay on your Mac and in the other collections.\(desktops)",
            answers: ["Remove", "Cancel"]
        )
    }

    static func removeDesktops(of name: String, count: Int) -> CollectionQuestion {
        let desktop = count == 1 ? "Desktop" : "Desktops"
        let windows = count == 1
            ? "The windows on its desktop move to another one."
            : "The windows on its desktops move to other ones."
        return CollectionQuestion(
            title: "Remove \(name)?",
            text: "Its apps stay on your Mac and in the other collections. \(windows) The app remembers your choice for the next time.",
            answers: ["Remove with Its \(desktop)", "Remove, Keep \(desktop)", "Cancel"]
        )
    }

    static func removeLeftOverDesktops(_ count: Int) -> CollectionQuestion {
        CollectionQuestion(
            title: count == 1 ? "Remove one desktop?" : "Remove \(count) desktops?",
            text: "No collection uses \(count == 1 ? "it. The windows on it" : "them. The windows on them") move to other desktops.",
            answers: [count == 1 ? "Remove Desktop" : "Remove Desktops", "Cancel"]
        )
    }

    /// Without a window, nobody could answer, so nothing happens.
    func ask(on window: NSWindow?, answer: @escaping (Int) -> Void) {
        guard let window else {
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = isWarning ? .warning : .informational
        answers.forEach { alert.addButton(withTitle: $0) }
        alert.beginSheetModal(for: window) { response in
            answer(response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue)
        }
    }
}
