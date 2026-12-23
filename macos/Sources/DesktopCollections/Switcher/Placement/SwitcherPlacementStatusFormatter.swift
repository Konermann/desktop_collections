import Foundation

struct SwitcherAppPlacementStatus {
    static let targetArrow = "→"

    var isMisplaced: Bool
    /// Short text on the tile. At most two lines.
    var note: String
    /// Full sentence for the tooltip.
    var detail: String

    /// The tile note as a single line that reads well when spoken.
    var accessibilityNote: String {
        note.replacingOccurrences(of: "\n\(Self.targetArrow) ", with: ", belongs on ")
            .replacingOccurrences(of: "\n", with: " ")
    }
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
    /// Short code for the tile, for example "M1 D2".
    var label: String
    /// Full monitor and desktop names for the tooltip.
    var detailLabel: String

    init(
        displayIndex: Int,
        desktopNumber: Int,
        spaceID: SpaceID,
        label: String,
        detailLabel: String? = nil
    ) {
        self.displayIndex = displayIndex
        self.desktopNumber = desktopNumber
        self.spaceID = spaceID
        self.label = label
        self.detailLabel = detailLabel ?? label
    }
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
        let locations = formattedSpaceLocations(knownSpaceIDs, as: \.detailLabel)
        let displayedLocations = formattedSpaceLocations(displayedSpaceIDs, as: \.label)
        let expectedLocations = formattedSpaceLocations(expectedSpaceIDs, as: \.detailLabel)
        let suggestedTargetSpaceID = placements
            .filter { !$0.isInExpectedCollection }
            .compactMap(\.suggestedTargetSpaceID)
            .first
        let suggestedTargetLocation = suggestedTargetSpaceID.flatMap(locationForSpaceID)

        let note: String
        if displayedLocations.isEmpty {
            note = "Desktop unknown"
        } else if managedWindowCount > 0 && correctPlacements.isEmpty {
            let currentNote = summarizedSpaceLocations(displayedLocations)
            if let suggestedTargetLocation {
                note = "\(currentNote)\n\(SwitcherAppPlacementStatus.targetArrow) \(suggestedTargetLocation.label)"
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
            let suggestion = suggestedTargetLocation.map {
                " Move a window to \($0.detailLabel) on the same monitor for this collection."
            } ?? ""
            detail = "\(appName) is on \(locations.joined(separator: ", ")); expected \(expectedLocations.joined(separator: ", ")).\(suggestion)"
        } else if !correctSpaceIDs.isEmpty && correctSpaceIDs != knownSpaceIDs {
            let correctLocations = formattedSpaceLocations(correctSpaceIDs, as: \.detailLabel)
            let otherLocations = formattedSpaceLocations(
                knownSpaceIDs.subtracting(correctSpaceIDs),
                as: \.detailLabel
            )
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

    private func formattedSpaceLocations(
        _ spaceIDs: Set<SpaceID>,
        as label: KeyPath<SwitcherSpaceLocation, String>
    ) -> [String] {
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
            .map { $0[keyPath: label] }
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
