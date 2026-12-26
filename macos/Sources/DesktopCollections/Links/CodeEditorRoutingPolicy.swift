import Foundation

enum CodeEditorURLScheme {
    static let supportedSchemes = ["vscode", "vscodium", "cursor"]
    /// Editors based on VS Code. Their links can reach extensions in the same way.
    private static let editorSchemes = supportedSchemes + [
        "code-oss", "antigravity", "kiro", "positron", "trae", "void", "windsurf"
    ]
    /// A file, a setting or a folder on a server.
    private static let sharedHosts: Set<String> = ["file", "settings", "vscode-remote"]

    /// Includes variants such as `vscode-insiders`.
    static func isEditorScheme(_ scheme: String) -> Bool {
        editorSchemes.contains { scheme == $0 || scheme.hasPrefix("\($0)-") }
    }

    static func preferredDeclaredScheme(in schemes: Set<String>) -> String? {
        supportedSchemes.first(where: schemes.contains)
    }

    /// Whether the link means the same in every editor. All others, for example the end of a sign-in, are
    /// made for an extension in one editor.
    static func isForEveryEditor(_ link: URL) -> Bool {
        sharedHosts.contains(link.host?.lowercased() ?? "")
    }

    /// The address of a link as an editor with these schemes knows it. Editors share their links except for
    /// the scheme.
    static func deliveryURL(for link: URL, editorSchemes: Set<String>) -> URL? {
        guard let scheme = link.scheme?.lowercased(), supportedSchemes.contains(scheme) else {
            return nil
        }
        if editorSchemes.contains(scheme) {
            return link
        }
        guard let ownScheme = preferredDeclaredScheme(in: editorSchemes),
              var components = URLComponents(url: link, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = ownScheme
        return components.url
    }
}

enum CodeEditorCandidateSource: Int, Comparable {
    case fallback
    case quickAccess
    case assignedCollection
    case explicitOverride

    static func < (lhs: CodeEditorCandidateSource, rhs: CodeEditorCandidateSource) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct CodeEditorRoutingCandidate: Equatable {
    var reference: RoutedApplicationReference
    var schemes: Set<String>
    var source: CodeEditorCandidateSource
    var hasCollectionWindow: Bool
    var isRunning: Bool
}

enum CodeEditorRoutingPolicy {
    /// A link that only one editor understands goes to an editor with its scheme, if there is one.
    static func preferredCandidate(
        from candidates: [CodeEditorRoutingCandidate],
        for link: URL
    ) -> CodeEditorRoutingCandidate? {
        let scheme = link.scheme?.lowercased() ?? ""
        let owners = CodeEditorURLScheme.isForEveryEditor(link)
            ? []
            : candidates.filter { $0.schemes.contains(scheme) }
        return (owners.isEmpty ? candidates : owners).sorted { lhs, rhs in
            if lhs.source != rhs.source {
                return lhs.source > rhs.source
            }
            if lhs.hasCollectionWindow != rhs.hasCollectionWindow {
                return lhs.hasCollectionWindow
            }
            if lhs.isRunning != rhs.isRunning {
                return lhs.isRunning
            }
            let nameOrder = lhs.reference.name.localizedStandardCompare(rhs.reference.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            let lhsPath = lhs.reference.bundlePath ?? lhs.reference.id
            let rhsPath = rhs.reference.bundlePath ?? rhs.reference.id
            return lhsPath.localizedStandardCompare(rhsPath) == .orderedAscending
        }.first
    }
}
