import Foundation

enum SwitcherIdentityMatcher {
    static func uniqueMatch<Candidate>(
        for identifiers: Set<String>,
        in candidates: [Candidate],
        id: (Candidate) -> String,
        aliases: (Candidate) -> Set<String>
    ) -> Candidate? {
        let directMatches = candidates.filter { identifiers.contains(id($0)) }
        if directMatches.count == 1 {
            return directMatches[0]
        }
        guard directMatches.isEmpty else {
            return nil
        }

        let aliasMatches = candidates.filter { !aliases($0).isDisjoint(with: identifiers) }
        return aliasMatches.count == 1 ? aliasMatches[0] : nil
    }
}
