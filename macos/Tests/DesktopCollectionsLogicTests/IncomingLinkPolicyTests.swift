import Foundation

func testIncomingLinkKinds() throws {
    func kind(_ link: String) -> IncomingLinkKind? {
        URL(string: link).flatMap(IncomingLinkPolicy.kind)
    }
    try expect(kind("https://example.org") == .web && kind("HTTP://example.org") == .web, "web addresses")
    try expect(kind("file:///srv/reports/page.html") == .web, "macOS sends web pages on the disk to the browser")
    try expect(kind("vscode://file/a") == .editor && kind("cursor://file/a") == .editor, "editor links")
    try expect(kind("desktop-collections://open/1") == .application, "app links")
    try expect(kind("mailto:robin") == nil && kind("page.html") == nil, "anything else")
}

func testDesktopCollectionsAppLinksParseSafely() throws {
    let routeID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    let collectionID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    var components = URLComponents()
    components.scheme = "desktop-collections"
    components.host = "open"
    components.path = "/\(routeID.uuidString)"
    components.queryItems = [
        URLQueryItem(name: "collection", value: collectionID.uuidString),
        URLQueryItem(name: "url", value: "vscode://file/project")
    ]
    let url = try require(components.url, "expected a valid Desktop Collections URL")

    let request = try IncomingLinkPolicy.parseDesktopCollectionsLink(url)
    try expect(request.routeID == routeID, "route ID should round-trip")
    try expect(request.collectionID == collectionID, "collection ID should round-trip")
    try expect(
        request.payloadURL?.absoluteString == "vscode://file/project",
        "nested payload should be decoded exactly once"
    )
}

func testDesktopCollectionsAppLinksRejectInvalidTargets() throws {
    let routeID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    let url = try require(
        URL(string: "desktop-collections://open/\(routeID.uuidString)?collection=not-a-uuid"),
        "expected URL construction"
    )
    try expectThrows(IncomingLinkError.unknownCollection) {
        _ = try IncomingLinkPolicy.parseDesktopCollectionsLink(url)
    }

    let request = DesktopCollectionsLinkRequest(routeID: routeID, collectionID: nil, payloadURL: nil)
    try expectThrows(IncomingLinkError.unknownRoute) {
        try IncomingLinkPolicy.validateKnownTargets(
            request,
            routeIDs: [],
            collectionIDs: []
        )
    }

    let recursiveURL = try require(
        URL(string: "desktop-collections://open/\(routeID.uuidString)?url=desktop-collections%3A%2F%2Fopen%2F\(routeID.uuidString)"),
        "expected recursive URL construction"
    )
    try expectThrows(IncomingLinkError.recursivePayload) {
        _ = try IncomingLinkPolicy.parseDesktopCollectionsLink(recursiveURL)
    }
}

func testGenericAppLinkPayloadSanitization() throws {
    let supported = try require(URL(string: "my-app://open/item"), "expected supported URL")
    try IncomingLinkPolicy.validateGenericPayload(
        supported,
        declaredSchemes: ["my-app"],
        sanitizationEnabled: true
    )

    let unsupported = try require(URL(string: "other-app://run/action"), "expected unsupported URL")
    try expectThrows(IncomingLinkError.unsafePayload) {
        try IncomingLinkPolicy.validateGenericPayload(
            unsupported,
            declaredSchemes: ["my-app"],
            sanitizationEnabled: true
        )
    }
    try IncomingLinkPolicy.validateGenericPayload(
        unsupported,
        declaredSchemes: ["my-app"],
        sanitizationEnabled: false
    )
    for link in ["file:///tmp/run.command", "JavaScript:alert(1)", "data:text/html,x", "blob:x"] {
        for sanitizationEnabled in [true, false] {
            try expectThrows(IncomingLinkError.unsafePayload) {
                try IncomingLinkPolicy.validateGenericPayload(
                    URL(string: link),
                    declaredSchemes: ["file", "javascript", "data", "blob"],
                    sanitizationEnabled: sanitizationEnabled
                )
            }
        }
    }
    try expectThrows(IncomingLinkError.unsafeVSCodeLink) {
        try IncomingLinkPolicy.validateGenericPayload(
            URL(string: "vscode-insiders://publisher.extension/run"),
            declaredSchemes: ["vscode-insiders"],
            sanitizationEnabled: true
        )
    }
    try IncomingLinkPolicy.validateGenericPayload(
        URL(string: "vscode-insiders://file/project/File.swift:10"),
        declaredSchemes: ["vscode-insiders"],
        sanitizationEnabled: true
    )
}

func testVSCodeLinkSanitization() throws {
    let fileURL = try require(
        URL(string: "vscode://file/project/File.swift:10:2"),
        "expected VS Code file URL"
    )
    try IncomingLinkPolicy.validateVSCodeURL(fileURL, sanitizationEnabled: true)

    let settingsURL = try require(
        URL(string: "vscode://settings/editor.wordWrap"),
        "expected VS Code settings URL"
    )
    try IncomingLinkPolicy.validateVSCodeURL(settingsURL, sanitizationEnabled: true)

    let remoteDirectoryURL = try require(
        URL(string: "vscode://vscode-remote/ssh-remote+server/srv/projects/sample"),
        "expected VS Code Remote SSH directory URL"
    )
    try IncomingLinkPolicy.validateVSCodeURL(remoteDirectoryURL, sanitizationEnabled: true)

    let remoteFileURL = try require(
        URL(string: "vscode://vscode-remote/ssh-remote+server/srv/projects/sample/.bashrc"),
        "expected VS Code Remote SSH file URL"
    )
    try IncomingLinkPolicy.validateVSCodeURL(remoteFileURL, sanitizationEnabled: true)

    let unsafeRemoteURL = try require(
        URL(string: "vscode://vscode-remote/dev-container+project/workspace"),
        "expected unsupported VS Code remote URL"
    )
    try expectThrows(IncomingLinkError.unsafeVSCodeLink) {
        try IncomingLinkPolicy.validateVSCodeURL(unsafeRemoteURL, sanitizationEnabled: true)
    }

    let extensionURL = try require(
        URL(string: "vscode://publisher.extension/run-command"),
        "expected VS Code extension URL"
    )
    try expectThrows(IncomingLinkError.unsafeVSCodeLink) {
        try IncomingLinkPolicy.validateVSCodeURL(extensionURL, sanitizationEnabled: true)
    }
    try IncomingLinkPolicy.validateVSCodeURL(extensionURL, sanitizationEnabled: false)
}

func testCodeEditorURLSchemeRouting() throws {
    try expect(
        CodeEditorURLScheme.preferredDeclaredScheme(in: ["cursor", "https"]) == "cursor",
        "Cursor should be recognized as a compatible editor"
    )
    try expect(
        CodeEditorURLScheme.preferredDeclaredScheme(in: ["vscodium"]) == "vscodium",
        "VSCodium should be recognized as a compatible editor"
    )

    let incoming = try require(
        URL(string: "vscode://vscode-remote/ssh-remote+server/srv/projects/sample/.bashrc"),
        "expected incoming VS Code URL"
    )
    let cursorURL = try require(
        CodeEditorURLScheme.deliveryURL(for: incoming, editorSchemes: ["cursor", "https"]),
        "expected Cursor delivery URL"
    )
    try expect(
        cursorURL.absoluteString ==
            "cursor://vscode-remote/ssh-remote+server/srv/projects/sample/.bashrc",
        "routing to a fork should only replace the outer URL scheme"
    )
}

func testCodeEditorRoutingCandidatePriority() throws {
    let link = try require(URL(string: "vscode://file/project/Main.swift"), "expected a link")
    let fallback = codeEditorCandidate(
        id: "fallback",
        name: "Visual Studio Code",
        source: .fallback,
        hasCollectionWindow: true,
        isRunning: true
    )
    let assigned = codeEditorCandidate(
        id: "assigned",
        name: "Visual Studio Code 3",
        source: .assignedCollection,
        hasCollectionWindow: false,
        isRunning: false
    )
    let override = codeEditorCandidate(
        id: "override",
        name: "Visual Studio Code 5",
        source: .explicitOverride,
        hasCollectionWindow: false,
        isRunning: false
    )
    try expect(
        CodeEditorRoutingPolicy.preferredCandidate(from: [fallback, assigned, override], for: link) == override,
        "an explicit collection override should win regardless of running state"
    )

    let assignedRunning = codeEditorCandidate(
        id: "assigned-running",
        name: "Visual Studio Code 2",
        source: .assignedCollection,
        hasCollectionWindow: false,
        isRunning: true
    )
    try expect(
        CodeEditorRoutingPolicy.preferredCandidate(from: [assigned, assignedRunning], for: link) == assignedRunning,
        "a running editor should win within the same source tier"
    )
}

func testIncomingLinkSecurityHardeningAndEditorSchemes() throws {
    let vscodiumURL = try require(
        URL(string: "vscodium://file/project/Main.swift"),
        "expected VSCodium URL"
    )
    try IncomingLinkPolicy.validateVSCodeURL(vscodiumURL, sanitizationEnabled: true)

    let cursorURL = try require(
        URL(string: "cursor://vscode-remote/ssh-remote+box/srv/app"),
        "expected Cursor Remote SSH URL"
    )
    try IncomingLinkPolicy.validateVSCodeURL(cursorURL, sanitizationEnabled: true)

    let rewritten = try require(
        CodeEditorURLScheme.deliveryURL(for: vscodiumURL, editorSchemes: ["cursor"]),
        "expected cross-fork scheme rewrite"
    )
    try expect(
        rewritten.absoluteString == "cursor://file/project/Main.swift",
        "cross-fork rewrite should preserve path while replacing scheme"
    )

    let routeID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
    let fragmentedURL = try require(
        URL(string: "desktop-collections://open/\(routeID.uuidString)#section"),
        "expected fragmented Desktop Collections URL"
    )
    try expectThrows(IncomingLinkError.invalidAction) {
        _ = try IncomingLinkPolicy.parseDesktopCollectionsLink(fragmentedURL)
    }

    let encodedNewline = try require(
        URL(string: "vscode://file/project/file%0Aname.swift"),
        "expected encoded control character URL"
    )
    try expectThrows(IncomingLinkError.controlCharacters) {
        try IncomingLinkPolicy.validateVSCodeURL(encodedNewline, sanitizationEnabled: true)
    }

    let encodedSlash = try require(
        URL(string: "vscode://file/project/a%2Fb"),
        "expected encoded slash path component URL"
    )
    try expectThrows(IncomingLinkError.unsafeVSCodeLink) {
        try IncomingLinkPolicy.validateVSCodeURL(encodedSlash, sanitizationEnabled: true)
    }

    let encodedBackslash = try require(
        URL(string: "vscode://file/project/a%5Cb"),
        "expected encoded backslash path component URL"
    )
    try expectThrows(IncomingLinkError.unsafeVSCodeLink) {
        try IncomingLinkPolicy.validateVSCodeURL(encodedBackslash, sanitizationEnabled: true)
    }

    let validWebURL = try require(URL(string: "https://example.com/docs?q=1"), "expected valid HTTPS URL")
    try IncomingLinkPolicy.validateWebURL(validWebURL)

    let emptyHostURL = try require(URL(string: "https:///only-path"), "expected empty-host HTTPS URL")
    try expectThrows(IncomingLinkError.invalidPayload) {
        try IncomingLinkPolicy.validateWebURL(emptyHostURL)
    }

    let ftpURL = try require(URL(string: "ftp://example.com/file"), "expected FTP URL")
    try expectThrows(IncomingLinkError.unsupportedScheme) {
        try IncomingLinkPolicy.validateWebURL(ftpURL)
    }
}

private func codeEditorCandidate(
    id: String,
    name: String,
    source: CodeEditorCandidateSource,
    hasCollectionWindow: Bool,
    isRunning: Bool
) -> CodeEditorRoutingCandidate {
    CodeEditorRoutingCandidate(
        reference: RoutedApplicationReference(id: id, name: name, bundlePath: "/Applications/\(name).app"),
        schemes: ["vscode"],
        source: source,
        hasCollectionWindow: hasCollectionWindow,
        isRunning: isRunning
    )
}
