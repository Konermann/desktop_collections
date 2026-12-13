import Foundation

struct SwitcherAppPlacementStatus {
    var isMisplaced: Bool
    var note: String
    var detail: String
}

struct SwitcherWindowPlacementSummary {
    var windowID: WindowID
    var spaceIDs: [SpaceID]
    var expectedSpaceIDs: [SpaceID]
    var suggestedTargetSpaceID: SpaceID?

    var isInExpectedCollection: Bool {
        !expectedSpaceIDs.isEmpty
    }
}

struct SwitcherSpaceLocation: Equatable {
    var displayIndex: Int
    var desktopNumber: Int
    var spaceID: SpaceID
    var label: String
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

struct SwitcherPlacementStatusFormatter {
    var locationForSpaceID: (SpaceID) -> SwitcherSpaceLocation?

    func status(
        appName: String,
        placements: [SwitcherWindowPlacementSummary],
        expectedSpaceIDs: Set<SpaceID>
    ) -> SwitcherAppPlacementStatus {
        let managedWindowCount = placements.count
        let correctPlacements = placements.filter(\.isInExpectedCollection)
        let knownSpaceIDs = Set(placements.flatMap(\.spaceIDs))
        let correctSpaceIDs = Set(correctPlacements.flatMap(\.expectedSpaceIDs))
        let displayedSpaceIDs = correctSpaceIDs.isEmpty ? knownSpaceIDs : correctSpaceIDs
        let locations = formattedSpaceLocations(Array(knownSpaceIDs))
        let displayedLocations = formattedSpaceLocations(Array(displayedSpaceIDs))
        let expectedLocations = formattedSpaceLocations(Array(expectedSpaceIDs))
        let suggestedTargetSpaceID = placements
            .filter { !$0.isInExpectedCollection }
            .compactMap(\.suggestedTargetSpaceID)
            .first
        let suggestedTargetLocation = suggestedTargetSpaceID
            .flatMap { formattedSpaceLocations([$0]).first }

        let note: String
        if displayedLocations.isEmpty {
            note = "Desktop unknown"
        } else if managedWindowCount > 0 && correctPlacements.isEmpty {
            let currentNote = summarizedSpaceLocations(displayedLocations)
            if let suggestedTargetLocation {
                note = "\(currentNote)\n-> \(suggestedTargetLocation)"
            } else {
                note = currentNote
            }
        } else {
            note = summarizedSpaceLocations(displayedLocations)
        }

        let isMisplaced = managedWindowCount > 0 && correctPlacements.isEmpty
        let detail: String
        if locations.isEmpty {
            detail = "\(appName): no Space-managed windows reported. Expected \(expectedLocations.joined(separator: ", "))."
        } else if isMisplaced {
            let suggestion = suggestedTargetLocation.map { " Move a window to \($0) on the same monitor for this collection." } ?? ""
            detail = "\(appName) is on \(locations.joined(separator: ", ")); expected \(expectedLocations.joined(separator: ", ")).\(suggestion)"
        } else if !correctSpaceIDs.isEmpty && correctSpaceIDs != knownSpaceIDs {
            let correctLocations = formattedSpaceLocations(Array(correctSpaceIDs))
            let otherLocations = formattedSpaceLocations(Array(knownSpaceIDs.subtracting(correctSpaceIDs)))
            detail = "\(appName) has a window in the selected collection on \(correctLocations.joined(separator: ", ")). Other windows are on \(otherLocations.joined(separator: ", ")). Expected \(expectedLocations.joined(separator: ", "))."
        } else {
            detail = "\(appName) is on \(locations.joined(separator: ", ")). Expected \(expectedLocations.joined(separator: ", "))."
        }

        return SwitcherAppPlacementStatus(
            isMisplaced: isMisplaced,
            note: note,
            detail: detail
        )
    }

    func formattedSpaceLocations(_ spaceIDs: [SpaceID]) -> [String] {
        spaceIDs
            .compactMap(locationForSpaceID)
            .sorted { lhs, rhs in
                if lhs.displayIndex != rhs.displayIndex {
                    return lhs.displayIndex < rhs.displayIndex
                }
                if lhs.desktopNumber != rhs.desktopNumber {
                    return lhs.desktopNumber < rhs.desktopNumber
                }
                return lhs.spaceID < rhs.spaceID
            }
            .map(\.label)
            .reduce(into: [String]()) { result, label in
                if !result.contains(label) {
                    result.append(label)
                }
            }
    }

    private func summarizedSpaceLocations(_ locations: [String]) -> String {
        if locations.count <= 2 {
            return locations.joined(separator: ", ")
        }
        return "\(locations.prefix(2).joined(separator: ", ")) +\(locations.count - 2)"
    }
}
