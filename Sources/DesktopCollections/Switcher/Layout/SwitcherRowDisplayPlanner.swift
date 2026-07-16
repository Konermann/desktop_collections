import Foundation

struct SwitcherDisplayedRowPlan: Equatable {
    var rowIndex: Int
    var role: String
}

enum SwitcherRowDisplayPlanner {
    static func displayedRows(
        rows: [SwitcherCollectionRow],
        selectedIndex: Int,
        returnIndexFromEverywhere: Int?,
        selectedConfigurationID: UUID?
    ) -> [SwitcherDisplayedRowPlan] {
        guard !rows.isEmpty else {
            return []
        }

        let currentIndex = max(0, min(selectedIndex, rows.count - 1))
        let selectedRow = rows[currentIndex]
        let everywhereIndex = rows.firstIndex { $0.isEverywhereRow }
        let normalIndices = rows.indices.filter { !rows[$0].isEverywhereRow }
        var plannedRows: [(Int, String)] = []

        if let everywhereIndex {
            plannedRows.append((everywhereIndex, selectedRow.isEverywhereRow ? "current" : "everywhere"))
        }

        if selectedRow.isEverywhereRow {
            let fallbackIndex = validReturnIndexFromEverywhere(rows: rows, returnIndex: returnIndexFromEverywhere) ??
                selectedConfigurationRowIndex(rows: rows, selectedConfigurationID: selectedConfigurationID)
            if rows.indices.contains(fallbackIndex),
               !rows[fallbackIndex].isEverywhereRow {
                plannedRows.append((fallbackIndex, "next"))
            }
        } else if let currentNormalPosition = normalIndices.firstIndex(of: currentIndex) {
            let normalCount = normalIndices.count
            if normalCount > 1 {
                plannedRows.append((normalIndices[(currentNormalPosition - 1 + normalCount) % normalCount], "previous"))
            }
            plannedRows.append((currentIndex, "current"))
            if normalCount > 1 {
                plannedRows.append((normalIndices[(currentNormalPosition + 1) % normalCount], "next"))
            }
        } else {
            plannedRows.append((currentIndex, "current"))
        }

        var seen = Set<UUID>()
        return plannedRows.compactMap { rowIndex, role in
            guard rows.indices.contains(rowIndex) else {
                return nil
            }
            let row = rows[rowIndex]
            guard !seen.contains(row.configuration.id) else {
                return nil
            }
            seen.insert(row.configuration.id)
            return SwitcherDisplayedRowPlan(rowIndex: rowIndex, role: role)
        }
    }

    static func selectedConfigurationRowIndex(
        rows: [SwitcherCollectionRow],
        selectedConfigurationID: UUID?
    ) -> Int {
        if let selectedConfigurationID,
           let rowIndex = rows.firstIndex(where: { !$0.isEverywhereRow && $0.configuration.id == selectedConfigurationID }) {
            return rowIndex
        }
        return rows.firstIndex { !$0.isEverywhereRow } ?? 0
    }

    static func validReturnIndexFromEverywhere(
        rows: [SwitcherCollectionRow],
        returnIndex: Int?
    ) -> Int? {
        guard let returnIndex,
              rows.indices.contains(returnIndex),
              !rows[returnIndex].isEverywhereRow else {
            return nil
        }
        return returnIndex
    }
}
