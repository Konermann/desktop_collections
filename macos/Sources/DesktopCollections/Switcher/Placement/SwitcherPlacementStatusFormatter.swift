import Foundation

/// What a tile says about its app. The table is in `shared/specs/switcher-and-search.md`.
struct SwitcherAppPlacementStatus: Equatable {
    enum Mark {
        case none, red, green, blue
    }

    var note: String
    var mark = Mark.none
    var isOnAllDesktops = false
    /// Sentences for the text that appears when the pointer rests on the tile.
    var detail = ""
}

enum SwitcherCollectionWindowPresence: Equatable {
    case present
    case absent
    case unknown
}

enum SwitcherWindowPresenceResolver {
    static func presence(
        expectedSpaceIDs: Set<SpaceID>,
        reportedWindowSpaceIDs: [[SpaceID]?]
    ) -> SwitcherCollectionWindowPresence {
        guard !expectedSpaceIDs.isEmpty else {
            return .unknown
        }

        if reportedWindowSpaceIDs.contains(where: { reportedSpaceIDs in
            guard let reportedSpaceIDs else {
                return false
            }
            return !Set(reportedSpaceIDs).isDisjoint(with: expectedSpaceIDs)
        }) {
            return .present
        }

        return reportedWindowSpaceIDs.contains(where: { $0 == nil }) ? .unknown : .absent
    }
}

/// Says where the windows of an app are, as seen from a collection.
struct SwitcherPlacementStatusFormatter: Equatable {
    struct Display: Equatable {
        var name: String
        /// The desktops by their number.
        var spaceIDs: [Int: SpaceID]
    }

    struct Collection: Equatable {
        var id: UUID
        var name: String
        var spaceIDs: Set<SpaceID>
    }

    var displays: [Display] = []
    var collections: [Collection] = []
    var desktopNames: [String: String] = [:]

    /// - Parameters:
    ///   - windows: The desktops of each window.
    ///   - isComplete: False if macOS did not say where all windows are.
    func status(windows: [Set<SpaceID>], isComplete: Bool, in collectionID: UUID) -> SwitcherAppPlacementStatus {
        guard displays.contains(where: { !$0.spaceIDs.isEmpty }), isComplete || !windows.isEmpty else {
            return SwitcherAppPlacementStatus(note: "Desktop unknown")
        }
        guard !windows.isEmpty else {
            return SwitcherAppPlacementStatus(note: "No window")
        }

        var status = SwitcherAppPlacementStatus(note: "", detail: detail(windows))
        let spaceIDs = windows.reduce(into: Set<SpaceID>()) { $0.formUnion($1) }
        let here = collections.first { $0.id == collectionID }?.spaceIDs.intersection(spaceIDs) ?? []
        if windows.contains(where: isOnAllDesktops) {
            status.isOnAllDesktops = true
            status.note = "All desktops"
        } else if !here.isEmpty {
            status.note = Self.shortened(places(of: here).map(\.code))
        } else {
            status.note = noteForOtherPlaces(spaceIDs)
            status.mark = .red
        }
        return status
    }

    /// With *Assign To: All Desktops* in the Dock, a window is on every desktop of its display. Some apps also do
    /// this themselves.
    func isOnAllDesktops(_ window: Set<SpaceID>) -> Bool {
        displays.contains { Self.isOnAllDesktops(window, of: $0) }
    }

    private static func isOnAllDesktops(_ window: Set<SpaceID>, of display: Display) -> Bool {
        display.spaceIDs.count > 1 && window.isSuperset(of: display.spaceIDs.values)
    }

    /// One or two names, or how many there are.
    static func summary(ofCollections names: [String]) -> String? {
        switch names.count {
        case 0: nil
        case 1, 2: names.joined(separator: ", ")
        default: "\(names.count) collections"
        }
    }

    private func noteForOtherPlaces(_ spaceIDs: Set<SpaceID>) -> String {
        let names = collections.filter { !$0.spaceIDs.isDisjoint(with: spaceIDs) }.map(\.name)
        if let names = Self.summary(ofCollections: names) {
            return "In \(names)"
        }
        let numbers = Set(places(of: spaceIDs).map(\.desktop)).sorted().map(String.init)
        switch numbers.count {
        // An app in full screen is on a desktop without a number.
        case 0: return "On another desktop"
        case 1: return "On desktop \(numbers[0])"
        default: return "On desktops \(numbers.joined(separator: ", "))"
        }
    }

    private struct Place: Hashable {
        var display: Int
        var desktop: Int

        /// Fits on every tile, for example "M1 D2".
        var code: String {
            WorkspaceNameFormatter.locationCode(displayIndex: display, desktopNumber: desktop)
        }
    }

    private func places(of spaceIDs: Set<SpaceID>) -> [Place] {
        displays.enumerated().flatMap { index, display in
            display.spaceIDs
                .filter { spaceIDs.contains($0.value) }
                .map { Place(display: index, desktop: $0.key) }
                .sorted { $0.desktop < $1.desktop }
        }
    }

    private static func shortened(_ codes: [String]) -> String {
        let first = codes.prefix(2).joined(separator: ", ")
        return codes.count > 2 ? "\(first) +\(codes.count - 2)" : first
    }

    /// For example "On Desktop 2 · Built-in Display."
    private func detail(_ windows: [Set<SpaceID>]) -> String {
        let spaceIDs = windows.reduce(into: Set<SpaceID>()) { $0.formUnion($1) }
        var names: [String] = []
        for (index, display) in displays.enumerated() {
            let desktops = windows.contains { Self.isOnAllDesktops($0, of: display) } ? ["all desktops"] :
                places(of: spaceIDs).filter { $0.display == index }.map { place in
                    WorkspaceNameFormatter.desktopName(
                        number: place.desktop,
                        customName: desktopNames[String(place.desktop)]
                    )
                }
            names += desktops.map { displays.count > 1 ? "\($0) · \(display.name)" : $0 }
        }
        guard !names.isEmpty else {
            return "On another desktop."
        }
        let more = names.count > 3 ? " and \(names.count - 3) more" : ""
        return "On \(names.prefix(3).joined(separator: ", "))\(more)."
    }
}
