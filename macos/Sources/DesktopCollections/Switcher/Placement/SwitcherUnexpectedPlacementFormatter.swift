import Foundation

enum SwitcherUnexpectedPlacementFormatter {
    static func status(
        for item: SwitcherItem,
        configuration: DesktopConfiguration,
        baseStatus: SwitcherAppPlacementStatus,
        targetConfigurationName: String? = nil
    ) -> SwitcherAppPlacementStatus {
        // Search result from another collection: say where it leads instead of calling it misplaced.
        if item.searchTargetConfigurationID != nil {
            let targetName = targetConfigurationName ?? "another collection"
            return SwitcherAppPlacementStatus(
                isMisplaced: true,
                note: "Switch to\n\(targetName)",
                detail: "\(item.name) is in \(targetName). Selecting it will switch the full collection before focusing the app. \(baseStatus.detail)"
            )
        }
        if item.collectionRole == .searchOnly {
            return SwitcherAppPlacementStatus(
                isMisplaced: false,
                note: baseStatus.note,
                detail: "\(item.name) is available from Search Only. \(baseStatus.detail)"
            )
        }
        guard item.collectionRole == .unexpectedlyPresent else {
            return baseStatus
        }

        let targetSummary = summarizedTargetLabels(item.unexpectedTargetLabels)
        let note = targetSummary.map { "\(baseStatus.note)\n\(SwitcherAppPlacementStatus.targetArrow) \($0)" } ??
            "Unassigned\n\(baseStatus.note)"
        let destination = item.unexpectedTargetLabels.isEmpty ?
            "" :
            " Assigned desktop\(item.unexpectedTargetLabels.count == 1 ? "" : "s"): \(item.unexpectedTargetLabels.joined(separator: ", "))."
        return SwitcherAppPlacementStatus(
            isMisplaced: false,
            note: note,
            detail: "\(item.name) has a window on \(configuration.name), but is not assigned to this collection.\(destination) \(baseStatus.detail)"
        )
    }

    private static func summarizedTargetLabels(_ labels: [String]) -> String? {
        guard let first = labels.first else {
            return nil
        }
        guard labels.count > 1 else {
            return first
        }
        return "\(first) +\(labels.count - 1)"
    }
}
