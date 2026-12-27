import Foundation

/// Decides what the tile of an app says, from where its windows are and why it is in a row.
enum SwitcherTileStatus {
    /// - Parameters:
    ///   - windows: Where the windows are, as seen from the collection of the row. Nil if the app is not running.
    ///   - searchTarget: The collection in which a search has found the app, if it is another one.
    static func status(
        for item: SwitcherItem,
        in row: SwitcherCollectionRow,
        windows: SwitcherAppPlacementStatus?,
        searchTarget: String? = nil,
        opensWindowPerCollection: Bool = false
    ) -> SwitcherAppPlacementStatus {
        var status = windows ??
            SwitcherAppPlacementStatus(note: item.launchURL == nil ? "Unavailable" : "Not running")
        if let searchTarget {
            status.note = "Switch to \(searchTarget)"
            status.mark = .red
            status.detail = ["In \(searchTarget).", status.detail].filter { !$0.isEmpty }.joined(separator: " ")
            return status
        }

        let isInQuickAccess = item.collectionRole == .everywhereMirror ||
            row.isEverywhereRow && item.collectionRole == .assigned
        if status.mark == .red, opensWindowPerCollection {
            status.detail += " Choosing it opens a window here."
        }
        if status.mark == .red, opensWindowPerCollection || isInQuickAccess {
            status.note = "Running"
            status.mark = .none
        }
        if isInQuickAccess {
            if item.showsEverywhereOpenWindowAccent {
                status.note = "Running"
                status.mark = .blue
            } else if row.isEverywhereRow {
                status.note = "Quick Access"
            }
            return status
        }
        // Such a window is at home in every collection.
        if status.isOnAllDesktops {
            return status
        }
        switch item.collectionRole {
        case .unexpectedlyPresent:
            let home = SwitcherPlacementStatusFormatter.summary(ofCollections: item.homeCollections)
            status.note = home.map { "From \($0)" } ?? SwitcherCollectionRow.unsortedName
            status.mark = .green
        case .searchOnly:
            let hasWindowHere = item.openWindowConfigurationIDs.contains(row.configuration.id)
            status.note = hasWindowHere ? "Only in search" : status.note
            status.mark = hasWindowHere ? .green : .none
        case .unsorted:
            // Wherever its window is, nobody has said that it belongs elsewhere.
            status.mark = .none
            if opensWindowPerCollection, !status.detail.isEmpty {
                status.note = "Running"
            }
        case .assigned, .everywhereMirror, .everywhereWindow:
            break
        }
        return status
    }
}
