import Foundation

struct SwitcherIconClickTarget: Equatable {
    var rowConfigurationID: UUID
    var itemDedupeKey: String
    var searchTargetConfigurationID: UUID?

    init(rowConfigurationID: UUID, item: SwitcherItem) {
        self.rowConfigurationID = rowConfigurationID
        itemDedupeKey = item.dedupeKey
        searchTargetConfigurationID = item.searchTargetConfigurationID
    }
}

struct SwitcherIconClickResolution: Equatable {
    var rowIndex: Int
    var itemIndex: Int
}

enum SwitcherIconClickResolver {
    static func resolve(
        _ target: SwitcherIconClickTarget,
        rows: [SwitcherCollectionRow],
        targetRowItems: [SwitcherItem]
    ) -> SwitcherIconClickResolution? {
        guard let rowIndex = rows.firstIndex(where: {
            $0.configuration.id == target.rowConfigurationID
        }),
        let itemIndex = targetRowItems.firstIndex(where: {
            $0.dedupeKey == target.itemDedupeKey &&
                $0.searchTargetConfigurationID == target.searchTargetConfigurationID
        }) else {
            return nil
        }

        return SwitcherIconClickResolution(
            rowIndex: rowIndex,
            itemIndex: itemIndex
        )
    }
}
