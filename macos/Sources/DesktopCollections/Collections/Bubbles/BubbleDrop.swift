import Foundation

/// Where somebody lets go of an app.
enum BubbleTarget: Equatable {
    /// More than one where bubbles overlap, and none beside them.
    case bubbles(Set<BubbleID>)
    case newCollection
}

/// What happens to an app that somebody lets go of, and how the page announces it.
struct BubbleDrop {
    let app: BubbleContent.App
    let target: BubbleTarget
    /// Whether the app also stays where it was.
    let keeps: Bool

    /// An app is exactly where it has been dropped. It cannot be only in search, or hidden, and somewhere else.
    static func places(from current: Set<AppPlace>, on target: Set<BubbleID>, keeps: Bool) -> Set<AppPlace> {
        let target = Set(target.compactMap(\.place))
        if target.isEmpty {
            return keeps ? current : []
        }
        for alone in [AppPlace.hidden, .searchOnly] where target.contains(alone) {
            return [alone]
        }
        return keeps ? target.union(current.subtracting([.hidden, .searchOnly])) : target
    }

    private var places: Set<AppPlace> {
        guard case .bubbles(let target) = target else {
            return []
        }
        return Self.places(from: app.app.places, on: target, keeps: keeps)
    }

    /// Whether the app gets a place without losing one.
    var isCopy: Bool {
        guard keeps, !app.app.places.isEmpty else {
            return false
        }
        return target == .newCollection || places.isStrictSuperset(of: app.app.places)
    }

    var takesOut: Bool {
        target == .bubbles([]) && !keeps && !app.app.places.isEmpty
    }

    /// A few words next to the pointer.
    func label(in content: BubbleContent) -> String {
        if target == .newCollection {
            return "New collection"
        }
        if places == [.hidden] {
            return "Hide"
        }
        if takesOut {
            return app.app.places == [.hidden] ? "Show again" : "Take out"
        }
        let names = names(of: places, in: content)
        return names.isEmpty ? "Not sorted yet" : names.joined(separator: " + ")
    }

    /// A sentence about what happens, and how to do the other thing.
    func explanation(in content: BubbleContent) -> String {
        let name = app.app.name
        let current = names(of: app.app.places, in: content)
        let next = names(of: places, in: content)
        if target == .newCollection {
            return "Makes a new collection with \(name)."
        }
        if places == [.hidden] {
            return "The switcher never shows \(name)."
        }
        if places == [.searchOnly] {
            return "\(name) shows up when you type its name, or where it has a window."
        }
        if app.app.places == [.hidden], places.isEmpty {
            return "The switcher shows \(name) again."
        }
        if places.isEmpty {
            return current.isEmpty ? "Drop \(name) into a collection." : "Takes \(name) out of \(current.listed)."
        }
        if places == app.app.places {
            return "\(name) stays in \(next.listed)."
        }
        let lost = names(of: app.app.places.subtracting(places).subtracting([.hidden, .searchOnly]), in: content)
        return lost.isEmpty
            ? "\(name) is then in \(next.listed)."
            : "Moves \(name) to \(next.listed). Hold ⌘ to keep it in \(lost.listed) too."
    }

    private func names(of places: Set<AppPlace>, in content: BubbleContent) -> [String] {
        content.bubbles.filter { $0.id.place.map(places.contains) ?? false }.map(\.name)
    }
}

/// What the page says about the thing under the pointer.
enum BubbleHint {
    static let whileCarried = "Let go wherever you like it. The order in the switcher stays the same."

    static func text(for element: BubbleScene.Element?, in content: BubbleContent) -> String? {
        guard let element else {
            return nil
        }
        return switch element {
        case .app(let id):
            content.app(id).map { "\($0.app.name): drag it where you need it, or click for its options." }
        case .addButton(let id):
            content[id].map { "Add any app to \($0.name)." }
        case .title(let id) where id.collectionID != nil:
            content[id].map { ($0.isVisible ? "Your displays show \($0.name) right now. " : "") + "Double click to rename it." }
        case .menu(let id):
            content[id].map { "More for \($0.name)." }
        case .title(let id), .bubble(let id):
            text(for: id, in: content)
        }
    }

    /// The same for somebody who uses the keyboard.
    static func text(forKeysOn element: BubbleScene.Element?, in content: BubbleContent) -> String? {
        switch element {
        case .title(let id), .menu(let id), .bubble(let id):
            content[id].map { bubble in
                let rename = id.collectionID == nil ? "" : " Return renames it."
                return "Space shows \(bubble.name) in the switcher. Option with an arrow key moves it.\(rename)"
            }
        case .app(let id):
            content.app(id).map { app in
                let places = app.app.places
                let delete = places.isEmpty ? "" : places == [.hidden] ? " Delete shows it again." : " Delete takes it out."
                return "Space opens the options of \(app.app.name).\(delete)"
            }
        case .addButton, nil:
            text(for: element, in: content)
        }
    }

    private static func text(for id: BubbleID, in content: BubbleContent) -> String? {
        switch id {
        case .place(.collection):
            content[id].map { "Click to see \($0.name) in the switcher. Drag or throw it wherever you like it." }
        case .place(.quickAccess):
            "Apps that you need everywhere. Give them a window in each collection, or one on all desktops."
        case .place(.searchOnly):
            "They show up when you type their name, or where they have a window."
        case .place(.hidden):
            "The switcher never shows these apps."
        case .unsorted:
            "Open, but in no collection. The switcher shows them above your first collection until you sort them."
        }
    }
}
