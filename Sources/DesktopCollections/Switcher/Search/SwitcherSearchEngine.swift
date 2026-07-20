import Foundation

enum SwitcherSearchEngine {
    private struct Match {
        var item: SwitcherItem
        var rank: Int
        var originalIndex: Int
    }

    static func results(
        query: String,
        collectionItems: [SwitcherItem],
        everywhereItems: [SwitcherItem],
        searchOnlyItems: [SwitcherItem] = [],
        additionalItems: [SwitcherItem] = []
    ) -> [SwitcherItem] {
        let normalizedQuery = normalized(query)
        guard !normalizedQuery.isEmpty else {
            return collectionItems
        }

        var seenKeys: Set<String> = []
        let candidates = (collectionItems + everywhereItems + searchOnlyItems + additionalItems).filter { item in
            seenKeys.insert(item.dedupeKey).inserted
        }

        return candidates.enumerated()
            .compactMap { index, item -> Match? in
                guard let rank = matchRank(name: item.name, query: normalizedQuery) else {
                    return nil
                }
                return Match(item: item, rank: rank, originalIndex: index)
            }
            .sorted { lhs, rhs in
                if lhs.rank != rhs.rank {
                    return lhs.rank < rhs.rank
                }
                return lhs.originalIndex < rhs.originalIndex
            }
            .map(\.item)
    }

    static func additionalItems(
        from rows: [SwitcherCollectionRow],
        excluding configurationID: UUID
    ) -> [SwitcherItem] {
        rows
            .filter { row in
                !row.isEverywhereRow && row.configuration.id != configurationID
            }
            .flatMap { row in
                row.items.map { item in
                    var targetedItem = item
                    targetedItem.searchTargetConfigurationID = row.configuration.id
                    return targetedItem
                }
            }
    }

    static func activationCollectionIndex(
        for item: SwitcherItem,
        rows: [SwitcherCollectionRow],
        fallback: Int
    ) -> Int {
        guard let targetID = item.searchTargetConfigurationID,
              let index = rows.firstIndex(where: { row in
                  !row.isEverywhereRow && row.configuration.id == targetID
              }) else {
            return fallback
        }
        return index
    }

    static func matchingItemIndex(
        for item: SwitcherItem,
        in items: [SwitcherItem]
    ) -> Int? {
        items.firstIndex { candidate in
            candidate.dedupeKey == item.dedupeKey
        }
    }

    private static func matchRank(name: String, query: String) -> Int? {
        let normalizedName = normalized(name)
        if normalizedName.hasPrefix(query) {
            return 0
        }
        if normalizedName.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .contains(where: { $0.hasPrefix(query) }) {
            return 1
        }
        if normalizedName.contains(query) {
            return 2
        }
        return isSubsequence(query, of: normalizedName) ? 3 : nil
    }

    private static func normalized(_ value: String) -> String {
        value
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isSubsequence(_ query: String, of name: String) -> Bool {
        var queryIndex = query.startIndex
        for character in name where queryIndex < query.endIndex {
            if character == query[queryIndex] {
                query.formIndex(after: &queryIndex)
            }
        }
        return queryIndex == query.endIndex
    }
}
