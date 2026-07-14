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
        preferredFamily: String?,
        useAnyAssignedBrowserFallback: Bool = true
    ) -> LinkBrowserCandidate? {
        let assignedSources: Set<LinkBrowserCandidateSource> = [.assignedCollection, .everyCollection]
        if let preferredFamily,
           let assignedFamilyCandidate = bestCandidate(in: candidates, where: { candidate in
               candidate.family == preferredFamily && assignedSources.contains(candidate.source)
           }) {
            return assignedFamilyCandidate
        }

        if useAnyAssignedBrowserFallback,
           let assignedCandidate = bestCandidate(in: candidates, where: { assignedSources.contains($0.source) }) {
            return assignedCandidate
        }

        if let preferredFamily,
           let familyCandidate = bestCandidate(in: candidates, where: { $0.family == preferredFamily }) {
            return familyCandidate
        }

        if let fallbackCandidate = bestCandidate(in: candidates, where: { $0.source == .fallback }) {
            return fallbackCandidate
        }
        return bestCandidate(in: candidates, where: { _ in true })
    }

    private static func bestCandidate(
        in candidates: [LinkBrowserCandidate],
        where predicate: (LinkBrowserCandidate) -> Bool
    ) -> LinkBrowserCandidate? {
        candidates.filter(predicate).sorted(by: candidateSort).first
    }

    private static func candidateSort(_ lhs: LinkBrowserCandidate, _ rhs: LinkBrowserCandidate) -> Bool {
        if lhs.source.rawValue != rhs.source.rawValue {
            return lhs.source.rawValue > rhs.source.rawValue
        }

        let nameOrder = lhs.reference.name.localizedStandardCompare(rhs.reference.name)
        if nameOrder != .orderedSame {
            return nameOrder == .orderedAscending
        }
        return lhs.reference.id.localizedStandardCompare(rhs.reference.id) == .orderedAscending
    }
}

enum CollectionBrowserWindowAction: Equatable {
    case standardApplication
    case launchApplication
    case createWindow
    case reuseWindow
}

enum CollectionBrowserWindowPolicy {
    static func action(
        mode: BrowserOpeningMode,
        hasRunningApplication: Bool,
        windowPresence: SwitcherCollectionWindowPresence,
        hasVisibleWindow: Bool
    ) -> CollectionBrowserWindowAction {
        guard mode == .collectionWindows else {
            return .standardApplication
        }
        guard hasRunningApplication else {
            return .launchApplication
        }

        switch windowPresence {
        case .present:
            return .reuseWindow
        case .absent:
            return .createWindow
        case .unknown:
            return hasVisibleWindow ? .reuseWindow : .createWindow
        }
    }

    static func newWindowArguments(family: String, urls: [URL]) -> [String]? {
        guard let firstURL = urls.first?.absoluteString else {
            return nil
        }

        let chromiumFamilies: Set<String> = ["brave", "chrome", "edge", "opera", "vivaldi"]
        if chromiumFamilies.contains(family) {
            return ["--new-window"] + urls.map(\.absoluteString)
        }

        let firefoxFamilies: Set<String> = ["firefox", "librewolf", "waterfox", "zen"]
        if firefoxFamilies.contains(family) {
            var arguments = ["-new-window", firstURL]
            for url in urls.dropFirst() {
                arguments.append(contentsOf: ["-new-tab", url.absoluteString])
            }
            return arguments
        }

        return nil
    }
}

enum BrowserApplicationClassifier {
    private static let chromiumAppModeKeys: Set<String> = [
        "CrAppModeShortcutID",
        "CrAppModeShortcutURL",
        "CrAppModeUserDataDir"
    ]

    static func isStandaloneWebApp(
        bundleIdentifier: String?,
        infoKeys: Set<String>
    ) -> Bool {
        if !infoKeys.isDisjoint(with: chromiumAppModeKeys) {
            return true
        }
        return bundleIdentifier?
            .lowercased()
            .hasPrefix("com.apple.safari.webapp.") == true
    }

    static func isBrowserCandidate(
        isStandaloneWebApp: Bool,
        supportsWebLinks: Bool,
        targetSupportsWebLinks: Bool
    ) -> Bool {
        !isStandaloneWebApp && (supportsWebLinks || targetSupportsWebLinks)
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

    static func displayName(for family: String) -> String {
        let names = [
            "arc": "Arc",
            "brave": "Brave",
            "chrome": "Chrome",
            "duckduckgo": "DuckDuckGo",
            "edge": "Microsoft Edge",
            "firefox": "Firefox",
            "librewolf": "LibreWolf",
            "opera": "Opera",
            "orion": "Orion",
            "safari": "Safari",
            "vivaldi": "Vivaldi",
            "waterfox": "Waterfox",
            "zen": "Zen"
        ]
        return names[family] ?? family.capitalized
    }
}
