import Foundation

struct SwitcherIdentityQuery: Equatable {
    var directIdentifiers: Set<String>
    var aliasIdentifiers: Set<String>

    var requiresExactApplicationInstance: Bool {
        aliasIdentifiers.isEmpty && directIdentifiers.contains { identifier in
            identifier.hasPrefix("/") &&
                URL(fileURLWithPath: identifier).pathExtension.lowercased() == "app"
        }
    }

    static func storedApp(
        storedID: String,
        stableID: String,
        equivalentIdentifiers: Set<String>
    ) -> SwitcherIdentityQuery {
        let isBundlePath = stableID.hasPrefix("/") &&
            URL(fileURLWithPath: stableID).pathExtension.lowercased() == "app"
        if isBundlePath {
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
        let directMatches = candidates.filter { query.directIdentifiers.contains(id($0)) }
        if directMatches.count == 1 {
            return directMatches[0]
        }
        guard directMatches.isEmpty else {
            return nil
        }

        let aliasMatches = candidates.filter {
            !aliases($0).isDisjoint(with: query.aliasIdentifiers)
        }
        return aliasMatches.count == 1 ? aliasMatches[0] : nil
    }
}
