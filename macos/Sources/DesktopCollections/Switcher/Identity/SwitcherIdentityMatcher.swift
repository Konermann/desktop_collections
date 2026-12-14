import Foundation

struct SwitcherIdentityQuery: Equatable {
    var directIdentifiers: Set<String>
    var aliasIdentifiers: Set<String>

    var requiresExactApplicationInstance: Bool {
        aliasIdentifiers.isEmpty && directIdentifiers.contains { Self.isAppBundlePath($0) }
    }

    static func storedApp(
        storedID: String,
        stableID: String,
        equivalentIdentifiers: Set<String>
    ) -> SwitcherIdentityQuery {
        if isAppBundlePath(stableID) {
            return SwitcherIdentityQuery(
                directIdentifiers: [storedID, stableID],
                aliasIdentifiers: []
            )
        }
        return SwitcherIdentityQuery(
            directIdentifiers: equivalentIdentifiers,
            aliasIdentifiers: equivalentIdentifiers
        )
    }

    static func isAppBundlePath(_ identifier: String) -> Bool {
        guard identifier.hasPrefix("/") else {
            return false
        }
        var end = identifier.endIndex
        while end > identifier.startIndex {
            let prev = identifier.index(before: end)
            if identifier[prev] == "/" {
                end = prev
            } else {
                break
            }
        }
        let trimmed = identifier[..<end]
        guard trimmed.count > 4 else {
            return false
        }
        let suffixStart = trimmed.index(end, offsetBy: -4)
        guard trimmed[trimmed.index(before: suffixStart)] != "/" else {
            return false
        }
        let suffix = trimmed[suffixStart..<end]
        return suffix.caseInsensitiveCompare(".app") == .orderedSame
    }
}

struct SwitcherIdentityIndex<Candidate> {
    private let candidates: [Candidate]
    private let directIndicesByID: [String: [Int]]
    private let aliasIndicesByIdentifier: [String: [Int]]

    init(
        candidates: [Candidate],
        id: (Candidate) -> String,
        aliases: (Candidate) -> Set<String>
    ) {
        self.candidates = candidates
        var directMap: [String: [Int]] = [:]
        directMap.reserveCapacity(candidates.count)
        var aliasMap: [String: [Int]] = [:]
        aliasMap.reserveCapacity(candidates.count * 3)
        for (index, candidate) in candidates.enumerated() {
            directMap[id(candidate), default: []].append(index)
            for alias in aliases(candidate) {
                aliasMap[alias, default: []].append(index)
            }
        }
        self.directIndicesByID = directMap
        self.aliasIndicesByIdentifier = aliasMap
    }

    func uniqueMatch(for query: SwitcherIdentityQuery) -> Candidate? {
        var matchedDirectIndex: Int?
        for identifier in query.directIdentifiers {
            guard let indices = directIndicesByID[identifier] else {
                continue
            }
            for index in indices {
                if let existing = matchedDirectIndex {
                    if existing != index {
                        return nil
                    }
                } else {
                    matchedDirectIndex = index
                }
            }
        }
        if let matchedDirectIndex {
            return candidates[matchedDirectIndex]
        }

        guard !query.aliasIdentifiers.isEmpty else {
            return nil
        }

        var matchedAliasIndex: Int?
        for identifier in query.aliasIdentifiers {
            guard let indices = aliasIndicesByIdentifier[identifier] else {
                continue
            }
            for index in indices {
                if let existing = matchedAliasIndex {
                    if existing != index {
                        return nil
                    }
                } else {
                    matchedAliasIndex = index
                }
            }
        }
        return matchedAliasIndex.map { candidates[$0] }
    }
}

enum SwitcherIdentityMatcher {
    static func uniqueMatch<Candidate>(
        for identifiers: Set<String>,
        in candidates: [Candidate],
        id: (Candidate) -> String,
        aliases: (Candidate) -> Set<String>
    ) -> Candidate? {
        uniqueMatch(
            for: SwitcherIdentityQuery(
                directIdentifiers: identifiers,
                aliasIdentifiers: identifiers
            ),
            in: candidates,
            id: id,
            aliases: aliases
        )
    }

    static func uniqueMatch<Candidate>(
        for query: SwitcherIdentityQuery,
        in candidates: [Candidate],
        id: (Candidate) -> String,
        aliases: (Candidate) -> Set<String>
    ) -> Candidate? {
        var matchedDirect: Candidate?
        for candidate in candidates where query.directIdentifiers.contains(id(candidate)) {
            if matchedDirect != nil {
                return nil
            }
            matchedDirect = candidate
        }
        if let matchedDirect {
            return matchedDirect
        }

        guard !query.aliasIdentifiers.isEmpty else {
            return nil
        }

        var matchedAlias: Candidate?
        for candidate in candidates where !aliases(candidate).isDisjoint(with: query.aliasIdentifiers) {
            if matchedAlias != nil {
                return nil
            }
            matchedAlias = candidate
        }
        return matchedAlias
    }
}
