import Foundation

struct LinkRoutingControlState: Equatable {
    var isActive: Bool
    var canChange: Bool
    var statusText: String

    /// - Parameters:
    ///   - otherApps: The names of the apps that get these links instead of this app.
    ///   - isPartial: Whether this app gets some of them.
    static func statusText(otherApps: [String], isPartial: Bool) -> String {
        otherApps.isEmpty ? "" : "\(isPartial ? "Some" : "They") open in \(otherApps.listed) at the moment."
    }
}

struct URLHandlerChangeState: Equatable {
    private(set) var pendingRoutingEnabledState: Bool?

    var canBeginChange: Bool {
        pendingRoutingEnabledState == nil
    }

    mutating func begin(routingEnabled: Bool) -> Bool {
        guard canBeginChange else {
            return false
        }
        pendingRoutingEnabledState = routingEnabled
        return true
    }

    mutating func finish() {
        pendingRoutingEnabledState = nil
    }

    func pendingControlState(
        enablingStatus: String,
        disablingStatus: String
    ) -> LinkRoutingControlState? {
        pendingRoutingEnabledState.map { isEnabling in
            LinkRoutingControlState(
                isActive: isEnabling,
                canChange: false,
                statusText: isEnabling ? enablingStatus : disablingStatus
            )
        }
    }
}

enum LinkBrowserCandidateSource: Int {
    case available = 100
    case fallback = 200
    case assignedCollection = 400
}

struct LinkBrowserCandidate: Equatable {
    var reference: LinkBrowserReference
    var family: String
    var source: LinkBrowserCandidateSource
}

enum LinkRoutingPolicy {
    static func preferredCandidate(
        from candidates: [LinkBrowserCandidate],
        preferredFamily: String?,
        useAnyAssignedBrowserFallback: Bool = true
    ) -> LinkBrowserCandidate? {
        let assignedSources: Set<LinkBrowserCandidateSource> = [.assignedCollection]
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

    /// Whether an app is made to show web pages. Others also accept web links, for example video players.
    /// - Parameter info: What the app says about itself in its `Info.plist`.
    static func isBrowser(bundleIdentifier: String?, info: [String: Any]) -> Bool {
        guard supportsWebLinks(info),
              !isStandaloneWebApp(bundleIdentifier: bundleIdentifier, infoKeys: Set(info.keys)) else {
            return false
        }
        return (info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []).contains { documents in
            let types = documents["LSItemContentTypes"] as? [String] ?? []
            let extensions = documents["CFBundleTypeExtensions"] as? [String] ?? []
            return types.contains("public.html") || extensions.contains { $0.lowercased() == "html" }
        }
    }

    static func supportsWebLinks(_ info: [String: Any]) -> Bool {
        (info["CFBundleURLTypes"] as? [[String: Any]] ?? []).contains { urlType in
            (urlType["CFBundleURLSchemes"] as? [String] ?? []).contains { ["http", "https"].contains($0.lowercased()) }
        }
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
            knownFamily.markers.contains { marker in
                matches(value: value, marker: marker)
            }
        }) {
            return knownFamily.family
        }

        return nil
    }

    private static func matches(value: String, marker: String) -> Bool {
        let valueTokens = tokens(in: value)
        let markerTokens = tokens(in: marker)
        guard !markerTokens.isEmpty,
              markerTokens.count <= valueTokens.count else {
            return false
        }
        return valueTokens.indices.dropLast(markerTokens.count - 1).contains { startIndex in
            Array(valueTokens[startIndex..<(startIndex + markerTokens.count)]) == markerTokens
        }
    }

    private static func tokens(in value: String) -> [Substring] {
        value.split { !$0.isLetter && !$0.isNumber }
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
