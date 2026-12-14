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

        let queryIsASCII = isASCII(normalizedQuery)
        let queryASCIIBytes = queryIsASCII ? Array(normalizedQuery.utf8) : []
        let queryCharacters = queryIsASCII ? [] : Array(normalizedQuery)

        let totalCount = collectionItems.count + everywhereItems.count +
            searchOnlyItems.count + additionalItems.count
        var seenKeys: Set<String> = []
        seenKeys.reserveCapacity(totalCount)
        var matches: [Match] = []
        matches.reserveCapacity(min(totalCount, 32))
        var candidateIndex = 0

        func evaluate(_ items: [SwitcherItem]) {
            for item in items {
                guard seenKeys.insert(item.dedupeKey).inserted else {
                    continue
                }
                let index = candidateIndex
                candidateIndex += 1
                if let rank = matchRank(
                    name: item.name,
                    normalizedQuery: normalizedQuery,
                    queryIsASCII: queryIsASCII,
                    queryASCIIBytes: queryASCIIBytes,
                    queryCharacters: queryCharacters
                ) {
                    matches.append(Match(item: item, rank: rank, originalIndex: index))
                }
            }
        }

        evaluate(collectionItems)
        evaluate(everywhereItems)
        evaluate(searchOnlyItems)
        evaluate(additionalItems)

        matches.sort { lhs, rhs in
            if lhs.rank != rhs.rank {
                return lhs.rank < rhs.rank
            }
            return lhs.originalIndex < rhs.originalIndex
        }
        return matches.map(\.item)
    }

    static func additionalItems(
        from rows: [SwitcherCollectionRow],
        excluding configurationID: UUID
    ) -> [SwitcherItem] {
        var result: [SwitcherItem] = []
        for row in rows where !row.isEverywhereRow && row.configuration.id != configurationID {
            result.reserveCapacity(result.count + row.items.count)
            for item in row.items {
                var targetedItem = item
                targetedItem.searchTargetConfigurationID = row.configuration.id
                result.append(targetedItem)
            }
        }
        return result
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

    private static func matchRank(
        name: String,
        normalizedQuery: String,
        queryIsASCII: Bool,
        queryASCIIBytes: [UInt8],
        queryCharacters: [Character]
    ) -> Int? {
        if queryIsASCII && isASCII(name) {
            return asciiMatchRank(name: name, queryBytes: queryASCIIBytes)
        }

        let normalizedName = normalized(name)
        if normalizedName.hasPrefix(normalizedQuery) {
            return 0
        }
        if hasWordPrefix(normalizedQuery, in: normalizedName) {
            return 1
        }
        if normalizedName.contains(normalizedQuery) {
            return 2
        }
        let queryChars = queryCharacters.isEmpty ? Array(normalizedQuery) : queryCharacters
        return isSubsequence(queryChars, of: normalizedName) ? 3 : nil
    }

    private static func asciiMatchRank(name: String, queryBytes: [UInt8]) -> Int? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(name.utf8.count)
        for byte in name.utf8 {
            bytes.append((byte >= 65 && byte <= 90) ? (byte + 32) : byte)
        }
        var start = 0
        var end = bytes.count
        while start < end && isASCIIWhitespace(bytes[start]) { start += 1 }
        while end > start && isASCIIWhitespace(bytes[end - 1]) { end -= 1 }
        let nameLength = end - start
        let queryLength = queryBytes.count
        guard nameLength >= queryLength else {
            return nil
        }

        // Rank 0: prefix
        var isPrefix = true
        for i in 0..<queryLength {
            if bytes[start + i] != queryBytes[i] {
                isPrefix = false
                break
            }
        }
        if isPrefix {
            return 0
        }

        // Rank 1: word-boundary prefix & Rank 2: substring in one scan
        var foundSubstring = false
        let limit = end - queryLength
        var pos = start
        while pos <= limit {
            if bytes[pos] == queryBytes[0] {
                var matched = true
                for i in 1..<queryLength {
                    if bytes[pos + i] != queryBytes[i] {
                        matched = false
                        break
                    }
                }
                if matched {
                    if pos == start || !isASCIIAlphanumeric(bytes[pos - 1]) {
                        return 1
                    }
                    foundSubstring = true
                }
            }
            pos += 1
        }
        if foundSubstring {
            return 2
        }

        // Rank 3: ordered subsequence
        var qIdx = 0
        for i in start..<end where qIdx < queryLength {
            if bytes[i] == queryBytes[qIdx] {
                qIdx += 1
            }
        }
        return qIdx == queryLength ? 3 : nil
    }

    private static func hasWordPrefix(_ query: String, in name: String) -> Bool {
        var atWordStart = true
        var idx = name.startIndex
        while idx < name.endIndex {
            let ch = name[idx]
            let isWordChar = ch.isLetter || ch.isNumber
            if isWordChar {
                if atWordStart && name[idx...].hasPrefix(query) {
                    return true
                }
                atWordStart = false
            } else {
                atWordStart = true
            }
            name.formIndex(after: &idx)
        }
        return false
    }

    private static func normalized(_ value: String) -> String {
        if isASCII(value) {
            var bytes: [UInt8] = []
            bytes.reserveCapacity(value.utf8.count)
            for byte in value.utf8 {
                bytes.append((byte >= 65 && byte <= 90) ? (byte + 32) : byte)
            }
            var start = 0
            var end = bytes.count
            while start < end && isASCIIWhitespace(bytes[start]) { start += 1 }
            while end > start && isASCIIWhitespace(bytes[end - 1]) { end -= 1 }
            return start == end ? "" : String(decoding: bytes[start..<end], as: UTF8.self)
        }

        return value
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isSubsequence(_ query: [Character], of name: String) -> Bool {
        var queryIndex = 0
        let count = query.count
        for character in name where queryIndex < count {
            if character == query[queryIndex] {
                queryIndex += 1
            }
        }
        return queryIndex == count
    }

    private static func isASCII(_ value: String) -> Bool {
        for byte in value.utf8 where byte >= 128 {
            return false
        }
        return true
    }

    private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == 32 || byte == 9 || byte == 10 || byte == 13 || byte == 11 || byte == 12
    }

    private static func isASCIIAlphanumeric(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 122) || (byte >= 65 && byte <= 90)
    }
}
