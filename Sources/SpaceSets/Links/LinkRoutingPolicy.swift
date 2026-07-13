import Foundation

enum LinkBrowserCandidateSource: Int {
    case available = 100
    case fallback = 200
    case everyCollection = 300
    case assignedCollection = 400
}

struct LinkBrowserCandidate: Equatable {
    var reference: LinkBrowserReference
    var family: String
    var source: LinkBrowserCandidateSource
}

enum LinkRoutingPolicy {
    enum OpenStrategy: Equatable {
        case runningProcess
        case launchApplication
    }

    static func openStrategy(hasRunningApplication: Bool) -> OpenStrategy {
        hasRunningApplication ? .runningProcess : .launchApplication
    }

    static func preferredCandidate(
        from candidates: [LinkBrowserCandidate],
        preferredFamily: String?
    ) -> LinkBrowserCandidate? {
        candidates.sorted { lhs, rhs in
            let lhsMatchesFamily = preferredFamily.map { lhs.family == $0 } ?? false
            let rhsMatchesFamily = preferredFamily.map { rhs.family == $0 } ?? false
            if lhsMatchesFamily != rhsMatchesFamily {
                return lhsMatchesFamily
            }
            if lhs.source.rawValue != rhs.source.rawValue {
                return lhs.source.rawValue > rhs.source.rawValue
            }

            let nameOrder = lhs.reference.name.localizedStandardCompare(rhs.reference.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.reference.id.localizedStandardCompare(rhs.reference.id) == .orderedAscending
        }.first
    }
}

enum BrowserFamilyClassifier {
    private static let knownFamilies: [(family: String, markers: [String])] = [
        ("librewolf", ["librewolf"]),
        ("waterfox", ["waterfox"]),
        ("zen", ["zen browser", "app.zen-browser", "zen-browser"]),
        ("firefox", ["firefox", "org.mozilla.firefox"]),
        ("brave", ["brave", "com.brave.browser"]),
        ("edge", ["microsoft edge", "com.microsoft.edgemac"]),
        ("vivaldi", ["vivaldi"]),
        ("opera", ["opera"]),
        ("orion", ["orion", "com.kagi.kagimacos"]),
        ("duckduckgo", ["duckduckgo"]),
        ("arc", ["arc", "company.thebrowser.browser"]),
        ("chrome", ["google chrome", "com.google.chrome", "chromium"]),
        ("safari", ["safari", "com.apple.safari"])
    ]

    static func knownFamily(identifiers: [String], name: String) -> String? {
        let values = ([name] + identifiers)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        for knownFamily in knownFamilies where values.contains(where: { value in
            knownFamily.markers.contains(where: value.contains)
        }) {
            return knownFamily.family
        }

        return nil
    }

    static func family(identifiers: [String], name: String) -> String? {
        if let knownFamily = knownFamily(identifiers: identifiers, name: name) {
            return knownFamily
        }

        return identifiers
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .first { !$0.isEmpty }
    }
}
