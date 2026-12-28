/// What the settings ask before they change desktops or remove a collection.
extension Question {
    static func addDesktop(displayCount: Int) -> Question {
        let place = displayCount > 1 ? " on each display" : ""
        return Question(
            title: "Add a desktop for this collection?",
            text: "Every collection can have a desktop of its own\(place). The app then adds one for each new collection, turns on the macOS shortcut that switches to it, and removes it together with the collection. You can change this under Desktops.",
            answers: ["Add Desktop", "I Manage Desktops Myself"],
            canCancel: false
        )
    }

    static func remove(_ name: String, appCount: Int, desktopCount: Int) -> Question {
        Question(
            title: "Remove \(name)?",
            losses: [collection(appCount)] + (desktopCount == 0 ? [] : [desktops("Its", desktopCount)]),
            keeps: [apps],
            answers: ["Remove Collection"]
        )
    }

    /// The first time a desktop would go.
    static func removeDesktops(of name: String, appCount: Int, count: Int) -> Question {
        let desktop = count == 1 ? "Desktop" : "Desktops"
        return Question(
            title: "Remove \(name)?",
            text: "The app remembers your choice for the next time. You can change it under Desktops.",
            losses: [collection(appCount), desktops("If you want, its", count)],
            keeps: [apps],
            answers: ["Remove with Its \(desktop)", "Remove, Keep \(desktop)"]
        )
    }

    static func removeLeftOverDesktops(_ count: Int) -> Question {
        Question(
            title: count == 1 ? "Remove one desktop?" : "Remove \(count) desktops?",
            losses: [
                count == 1
                    ? "A desktop that no collection uses. The windows on it move to another one."
                    : "\(count) desktops that no collection uses. The windows on them move to other ones."
            ],
            keeps: ["Your collections, their desktops and all windows"],
            answers: [count == 1 ? "Remove Desktop" : "Remove Desktops"]
        )
    }

    private static let apps = "The apps themselves, also in your other collections"

    private static func collection(_ appCount: Int) -> String {
        switch appCount {
        case 0: "The collection"
        case 1: "The collection and its list with one app"
        default: "The collection and its list of \(appCount) apps"
        }
    }

    private static func desktops(_ start: String, _ count: Int) -> String {
        count == 1
            ? "\(start) desktop. The windows on it move to another one."
            : "\(start) \(count) desktops. The windows on them move to other ones."
    }
}
