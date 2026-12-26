import Foundation

struct DesktopCollectionsLinkRequest: Equatable {
    var routeID: UUID
    var collectionID: UUID?
    var payloadURL: URL?
}

enum IncomingLinkError: LocalizedError, Equatable {
    case unsupportedScheme
    case tooLong
    case controlCharacters
    case malformedEncoding
    case invalidAction
    case invalidRouteID
    case duplicateParameter(String)
    case unknownParameter(String)
    case unknownRoute
    case unknownCollection
    case invalidPayload
    case recursivePayload
    case unsafePayload
    case unsafeVSCodeLink

    var errorDescription: String? {
        switch self {
        case .unsupportedScheme: "Unsupported link scheme."
        case .tooLong: "The link is too long."
        case .controlCharacters: "The link contains control characters."
        case .malformedEncoding: "The link contains malformed percent encoding."
        case .invalidAction: "The Desktop Collections link action is invalid."
        case .invalidRouteID: "The Desktop Collections route ID is invalid."
        case .duplicateParameter(let name): "The link repeats the \(name) parameter."
        case .unknownParameter: "The link contains an unknown parameter."
        case .unknownRoute: "The link targets an application that is not allowed."
        case .unknownCollection: "The link targets an unknown collection."
        case .invalidPayload: "The application payload is not a valid absolute URL."
        case .recursivePayload: "Desktop Collections links cannot route another Desktop Collections link."
        case .unsafePayload: "The target application does not declare support for this payload scheme."
        case .unsafeVSCodeLink:
            "Only VS Code file, settings, and Remote SSH links are allowed while sanitizing is enabled."
        }
    }
}

enum IncomingLinkKind {
    /// Web addresses and pages on the disk, which macOS sends to the default browser as well.
    case web
    case editor
    case application
}

enum IncomingLinkPolicy {
    static let maximumURLByteCount = 16 * 1024
    static let maximumWebURLByteCount = 2 * 1024 * 1024
    /// Schemes that read local files or run scripts. Never allowed, whatever the app declares.
    private static let blockedPayloadSchemes: Set<String> = ["file", "javascript", "data", "blob"]
    static let desktopCollectionsScheme = "desktop-collections"

    static func kind(of url: URL) -> IncomingLinkKind? {
        switch url.scheme?.lowercased() {
        case "http", "https", "file": .web
        case let scheme? where CodeEditorURLScheme.supportedSchemes.contains(scheme): .editor
        case desktopCollectionsScheme: .application
        default: nil
        }
    }

    static func parseDesktopCollectionsLink(_ url: URL) throws -> DesktopCollectionsLinkRequest {
        try validateEnvelope(url)
        guard url.scheme?.lowercased() == desktopCollectionsScheme else {
            throw IncomingLinkError.unsupportedScheme
        }
        guard url.host?.lowercased() == "open" else {
            throw IncomingLinkError.invalidAction
        }

        let pathParts = url.path.split(separator: "/", omittingEmptySubsequences: true)
        guard pathParts.count == 1,
              let routeID = UUID(uuidString: String(pathParts[0])) else {
            throw IncomingLinkError.invalidRouteID
        }

        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw IncomingLinkError.malformedEncoding
        }
        guard components.fragment == nil else {
            throw IncomingLinkError.invalidAction
        }
        var values: [String: String] = [:]
        for item in components.queryItems ?? [] {
            guard item.name == "collection" || item.name == "url" else {
                throw IncomingLinkError.unknownParameter(item.name)
            }
            guard values[item.name] == nil else {
                throw IncomingLinkError.duplicateParameter(item.name)
            }
            values[item.name] = item.value ?? ""
        }

        let collectionID: UUID?
        if let value = values["collection"] {
            guard let parsedID = UUID(uuidString: value) else {
                throw IncomingLinkError.unknownCollection
            }
            collectionID = parsedID
        } else {
            collectionID = nil
        }

        let payloadURL: URL?
        if let value = values["url"] {
            guard let parsedURL = URL(string: value), parsedURL.scheme != nil else {
                throw IncomingLinkError.invalidPayload
            }
            try validatePayloadEnvelope(parsedURL)
            guard parsedURL.scheme?.lowercased() != desktopCollectionsScheme else {
                throw IncomingLinkError.recursivePayload
            }
            payloadURL = parsedURL
        } else {
            payloadURL = nil
        }

        return DesktopCollectionsLinkRequest(
            routeID: routeID,
            collectionID: collectionID,
            payloadURL: payloadURL
        )
    }

    static func validateKnownTargets(
        _ request: DesktopCollectionsLinkRequest,
        routeIDs: Set<UUID>,
        collectionIDs: Set<UUID>
    ) throws {
        guard routeIDs.contains(request.routeID) else {
            throw IncomingLinkError.unknownRoute
        }
        if let collectionID = request.collectionID,
           !collectionIDs.contains(collectionID) {
            throw IncomingLinkError.unknownCollection
        }
    }

    static func validateGenericPayload(
        _ payloadURL: URL?,
        declaredSchemes: Set<String>,
        sanitizationEnabled: Bool
    ) throws {
        guard let payloadURL else {
            return
        }
        try validatePayloadEnvelope(payloadURL)
        guard let scheme = payloadURL.scheme?.lowercased(), !scheme.isEmpty else {
            throw IncomingLinkError.invalidPayload
        }
        guard scheme != desktopCollectionsScheme else {
            throw IncomingLinkError.recursivePayload
        }
        guard !blockedPayloadSchemes.contains(scheme) else {
            throw IncomingLinkError.unsafePayload
        }
        guard sanitizationEnabled else {
            return
        }
        guard declaredSchemes.contains(where: { $0.lowercased() == scheme }) else {
            throw IncomingLinkError.unsafePayload
        }
        if CodeEditorURLScheme.isEditorScheme(scheme) {
            try validateEditorTarget(payloadURL)
        }
    }

    /// Checks what macOS sends to the default browser. Only the system opens files this way, so they are
    /// fine here but never as the payload of an app link.
    static func validateBrowserURL(_ url: URL) throws {
        guard url.isFileURL else {
            try validateWebURL(url)
            return
        }
        guard url.path.hasPrefix("/"), ["", "localhost"].contains(url.host?.lowercased() ?? "") else {
            throw IncomingLinkError.invalidPayload
        }
    }

    /// Browsers check web links themselves. This app is the default browser, so a link refused here
    /// is a dead click: only refuse what cannot be a web address.
    static func validateWebURL(_ url: URL) throws {
        guard isWebURL(url) else {
            throw IncomingLinkError.unsupportedScheme
        }
        let string = url.absoluteString
        guard string.utf8.count <= maximumWebURLByteCount else {
            throw IncomingLinkError.tooLong
        }
        guard !string.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw IncomingLinkError.controlCharacters
        }
        guard let host = url.host, !host.isEmpty else {
            throw IncomingLinkError.invalidPayload
        }
    }

    static func validateVSCodeURL(_ url: URL, sanitizationEnabled: Bool) throws {
        try validateEnvelope(url)
        guard let scheme = url.scheme?.lowercased(),
              CodeEditorURLScheme.supportedSchemes.contains(scheme) else {
            throw IncomingLinkError.unsupportedScheme
        }
        if sanitizationEnabled {
            try validateEditorTarget(url)
        }
    }

    /// Refuses links to extensions, which can do anything the extension offers.
    private static func validateEditorTarget(_ url: URL) throws {
        let suppliedCredential = url.password
        guard url.user == nil, suppliedCredential == nil, url.port == nil,
              let host = url.host?.lowercased() else {
            throw IncomingLinkError.unsafeVSCodeLink
        }

        switch host {
        case "file":
            guard url.query == nil, url.fragment == nil,
                  !url.path.isEmpty,
                  safePathComponents(url) else {
                throw IncomingLinkError.unsafeVSCodeLink
            }
        case "settings":
            let key = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
            guard url.query == nil, url.fragment == nil,
                  !key.isEmpty, key.count <= 256,
                  key.unicodeScalars.allSatisfy(allowed.contains) else {
                throw IncomingLinkError.unsafeVSCodeLink
            }
        case "vscode-remote":
            guard safeRemoteSSHPath(url) else {
                throw IncomingLinkError.unsafeVSCodeLink
            }
        default:
            throw IncomingLinkError.unsafeVSCodeLink
        }
    }

    private static func isWebURL(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        return scheme == "http" || scheme == "https"
    }

    private static func validatePayloadEnvelope(_ url: URL) throws {
        if isWebURL(url) {
            try validateWebURL(url)
        } else {
            try validateEnvelope(url)
        }
    }

    private static func validateEnvelope(_ url: URL) throws {
        let string = url.absoluteString
        guard string.utf8.count <= maximumURLByteCount else {
            throw IncomingLinkError.tooLong
        }
        guard !containsDisallowedControlOrFormatScalars(string) else {
            throw IncomingLinkError.controlCharacters
        }
        // An undecodable link could hide control characters from the check below.
        guard hasValidPercentEscapes(string), let decoded = string.removingPercentEncoding else {
            throw IncomingLinkError.malformedEncoding
        }
        guard !containsDisallowedControlOrFormatScalars(decoded) else {
            throw IncomingLinkError.controlCharacters
        }
    }

    private static func containsDisallowedControlOrFormatScalars(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            CharacterSet.controlCharacters.contains(scalar) ||
                scalar.properties.generalCategory == .format
        }
    }

    private static func safePathComponents(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        return components.percentEncodedPath
            .split(separator: "/", omittingEmptySubsequences: true)
            .allSatisfy { component in
                guard let decoded = String(component).removingPercentEncoding else {
                    return false
                }
                return decoded != "." && decoded != ".." &&
                    !decoded.contains("/") && !decoded.contains("\\") &&
                    !containsDisallowedControlOrFormatScalars(decoded)
            }
    }

    private static func safeRemoteSSHPath(_ url: URL) -> Bool {
        guard url.query == nil, url.fragment == nil,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        let pathComponents = components.percentEncodedPath
            .split(separator: "/", omittingEmptySubsequences: true)
        guard let encodedTarget = pathComponents.first,
              let target = String(encodedTarget).removingPercentEncoding,
              target.hasPrefix("ssh-remote+") else {
            return false
        }

        let remoteName = String(target.dropFirst("ssh-remote+".count))
        let allowed = CharacterSet.alphanumerics.union(
            CharacterSet(charactersIn: "._@:-[]")
        )
        return !remoteName.isEmpty && remoteName.count <= 255 &&
            remoteName.unicodeScalars.allSatisfy(allowed.contains) &&
            safePathComponents(url)
    }

    private static func hasValidPercentEscapes(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        var index = 0
        while index < bytes.count {
            guard bytes[index] == 0x25 else {
                index += 1
                continue
            }
            guard index + 2 < bytes.count,
                  isHexDigit(bytes[index + 1]),
                  isHexDigit(bytes[index + 2]) else {
                return false
            }
            index += 3
        }
        return true
    }

    private static func isHexDigit(_ value: UInt8) -> Bool {
        (0x30...0x39).contains(value) ||
            (0x41...0x46).contains(value) ||
            (0x61...0x66).contains(value)
    }
}

enum CodeEditorURLScheme {
    static let supportedSchemes = ["vscode", "vscodium", "cursor"]
    /// Editors based on VS Code. Their links can reach extensions in the same way.
    private static let editorSchemes = supportedSchemes + [
        "code-oss", "antigravity", "kiro", "positron", "trae", "void", "windsurf"
    ]

    /// Includes variants such as `vscode-insiders`.
    static func isEditorScheme(_ scheme: String) -> Bool {
        editorSchemes.contains { scheme == $0 || scheme.hasPrefix("\($0)-") }
    }

    static func preferredDeclaredScheme(in schemes: Set<String>) -> String? {
        let normalized = Set(schemes.map { $0.lowercased() })
        return supportedSchemes.first { normalized.contains($0) }
    }

    static func deliveryURL(for incomingURL: URL, targetScheme: String) -> URL? {
        let targetScheme = targetScheme.lowercased()
        guard let incomingScheme = incomingURL.scheme?.lowercased(),
              supportedSchemes.contains(incomingScheme),
              supportedSchemes.contains(targetScheme),
              var components = URLComponents(url: incomingURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = targetScheme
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
    var source: CodeEditorCandidateSource
    var hasCollectionWindow: Bool
    var isRunning: Bool
}

enum CodeEditorRoutingPolicy {
    static func preferredCandidate(
        from candidates: [CodeEditorRoutingCandidate]
    ) -> CodeEditorRoutingCandidate? {
        candidates.sorted { lhs, rhs in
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
