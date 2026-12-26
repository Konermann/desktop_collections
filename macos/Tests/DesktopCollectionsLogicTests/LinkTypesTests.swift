import AppKit

private let app = testApp

/// Imitates how macOS decides which app opens a link.
private final class FakeLinkTypes {
    struct Refusal: Error {}

    private let folder = AppPaths.support.appendingPathComponent("Link types \(UUID().uuidString)", isDirectory: true)
    private var installed: [(application: URL, schemes: [String])] = []
    private(set) var ownApplication = URL(fileURLWithPath: "/")
    private(set) var requests: [String] = []
    var defaults: [String: URL] = [:]
    var refusedSchemes: Set<String> = []
    /// A request for one of these changes all of them.
    var connectedSchemes: Set<String> = []

    init(ownSchemes: [String]) throws {
        ownApplication = try install(
            "Desktop Collections", identifier: "io.github.konermann.desktopcollections", schemes: ownSchemes
        )
    }

    /// The newest app gets the links that nobody opened before.
    @discardableResult
    func install(_ name: String, identifier: String, schemes: [String]) throws -> URL {
        let application = try makeApplicationBundle(name, identifier: identifier, schemes: schemes, in: folder)
        installed.append((application, schemes))
        for scheme in schemes where defaults[scheme] == nil || defaults[scheme] == ownApplication {
            defaults[scheme] = application
        }
        return application
    }

    func names() -> [String: String] {
        defaults.mapValues { $0.deletingPathExtension().lastPathComponent }
    }

    var registry: LinkTypeRegistry {
        LinkTypeRegistry(
            ownApplication: ownApplication,
            defaultApplication: { [unowned self] in defaults[$0] },
            applications: { [unowned self] scheme in
                installed.filter { $0.schemes.contains(scheme) }.map(\.application)
            },
            register: { _ in },
            setDefaultApplication: { [unowned self] application, scheme, completion in
                requests.append(scheme)
                guard !refusedSchemes.contains(scheme) else {
                    completion(Refusal())
                    return
                }
                for changed in connectedSchemes.contains(scheme) ? connectedSchemes : [scheme] {
                    defaults[changed] = application
                }
                completion(nil)
            },
            settlingTime: 0
        )
    }
}

private func waitForChange(_ isDone: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(5)
    while !isDone(), Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
    try expect(isDone(), "the change should end")
}

private func makeEditors(on linkTypes: FakeLinkTypes) throws -> CodeLinkRoutingController {
    app.settings = AppSettings(selectedConfigurationID: nil, configurations: [
        DesktopConfiguration(id: UUID(), name: "Work", assignments: [:]),
        DesktopConfiguration(id: UUID(), name: "Home", assignments: [:])
    ])
    app.settings.selectedConfigurationID = app.settings.configurations[0].id
    app.settings.codeLinkRoutingEnabled = false
    return CodeLinkRoutingController(
        app: app,
        applicationResolver: app.routedApplicationResolver,
        deliveryService: app.applicationLinkDeliveryService,
        registry: linkTypes.registry
    )
}

func testLinkTypesChangeOnlyWhatIsMissing() throws {
    let linkTypes = try FakeLinkTypes(ownSchemes: ["http", "https"])
    linkTypes.connectedSchemes = ["http", "https"]
    try linkTypes.install("Browser", identifier: "com.example.browser", schemes: ["http", "https"])
    let binding = DefaultURLHandlerBinding(schemes: ["http", "https"], registry: linkTypes.registry)

    var results: [Error?] = []
    binding.takeOver(stateDidChange: {}, completion: { results.append($0) })
    try expect(!binding.canChange, "a second change has to wait")
    try waitForChange { binding.canChange }
    try expect(linkTypes.requests == ["http"], "macOS refuses a request that changes nothing, got \(linkTypes.requests)")
    try expect(linkTypes.names() == ["http": "Desktop Collections", "https": "Desktop Collections"], "both should come here")

    linkTypes.connectedSchemes = []
    try linkTypes.install("Other", identifier: "com.example.other", schemes: ["https"])
    binding.takeOver(stateDidChange: {}, completion: { results.append($0) })
    try waitForChange { binding.canChange }
    try expect(linkTypes.requests == ["http", "https"], "only the missing type should be repaired, got \(linkTypes.requests)")
    try expect(results.count == 2 && results.allSatisfy { $0 == nil }, "both changes should succeed")

    linkTypes.refusedSchemes = ["http"]
    try linkTypes.install("Third", identifier: "com.example.third", schemes: ["http"])
    binding.takeOver(stateDidChange: {}, completion: { results.append($0) })
    try waitForChange { binding.canChange }
    try expect(results.last.flatMap { $0 } is FakeLinkTypes.Refusal, "the problem should be reported")
}

func testEditorLinksComeHereAndGoBack() throws {
    let linkTypes = try FakeLinkTypes(ownSchemes: CodeEditorURLScheme.supportedSchemes)
    try linkTypes.install("Code", identifier: "com.example.code", schemes: ["vscode"])
    try linkTypes.install("Cursor", identifier: "com.example.cursor", schemes: ["cursor"])
    let before = linkTypes.names()
    try expect(
        before == ["vscode": "Code", "cursor": "Cursor", "vscodium": "Desktop Collections"],
        "links without an editor come here in any case, got \(before)"
    )
    let editors = try makeEditors(on: linkTypes)
    var state = editors.controlState()
    try expect(!state.isActive && state.statusText == "They open in Code and Cursor at the moment.", "got \(state)")

    editors.setRoutingEnabled(true)
    try expect(editors.controlState().isActive && !editors.controlState().canChange, "the switch should wait for macOS")
    try waitForChange { editors.controlState().canChange }
    try expect(Set(linkTypes.names().values) == ["Desktop Collections"], "all editor links should come here")
    try expect(linkTypes.requests == ["vscode", "cursor"], "nothing else should change, got \(linkTypes.requests)")
    try expect(editors.controlState() == LinkRoutingControlState(isActive: true, canChange: true, statusText: ""), "on needs no words")
    try expect(app.settings.previousEditors.map(\.name) == ["Code", "Cursor"], "both should be remembered")

    // An editor that is installed later takes its links.
    try linkTypes.install("VSCodium", identifier: "com.example.codium", schemes: ["vscodium"])
    state = editors.controlState()
    try expect(!state.isActive && state.statusText == "Some open in VSCodium at the moment.", "got \(state)")
    editors.applySetting()
    try waitForChange { editors.controlState().canChange }
    try expect(editors.controlState().isActive, "the next start should get these links as well")

    editors.setRoutingEnabled(false)
    try waitForChange { editors.controlState().canChange }
    try expect(
        linkTypes.names() == ["vscode": "Code", "cursor": "Cursor", "vscodium": "VSCodium"],
        "each editor should get its own links back, got \(linkTypes.names())"
    )
    try expect(!editors.controlState().isActive, "the switch should be off")
}

/// It took only `vscode` links and remembered only their previous app.
func testEditorLinksOfAnOlderVersionGoBack() throws {
    let linkTypes = try FakeLinkTypes(ownSchemes: CodeEditorURLScheme.supportedSchemes)
    let copy = try linkTypes.install("Code Copy", identifier: "com.example.copy", schemes: ["vscode"])
    try linkTypes.install("Code", identifier: "com.example.code", schemes: ["vscode"])
    try linkTypes.install("Cursor", identifier: "com.example.cursor", schemes: ["cursor"])
    let editors = try makeEditors(on: linkTypes)
    linkTypes.defaults = linkTypes.defaults.mapValues { _ in linkTypes.ownApplication }
    app.settings.codeLinkRoutingFallbackEditor = RoutedApplicationReference(
        id: "com.example.copy", name: "Code Copy", bundlePath: copy.path
    )

    editors.setRoutingEnabled(false)
    try waitForChange { editors.controlState().canChange }
    let names = linkTypes.names()
    try expect(names["vscode"] == "Code Copy" && names["cursor"] == "Cursor", "got \(names)")
}

func testEditorLinksFindTheirEditor() throws {
    let linkTypes = try FakeLinkTypes(ownSchemes: CodeEditorURLScheme.supportedSchemes)
    try linkTypes.install("Code", identifier: "com.example.code", schemes: ["vscode"])
    let cursor = try linkTypes.install("Cursor", identifier: "com.example.cursor", schemes: ["cursor", "https"])
    let codeCopy = try linkTypes.install("Code Copy", identifier: "com.example.copy", schemes: ["vscode"])
    let editors = try makeEditors(on: linkTypes)
    app.settings.configurations[0].preferredCodeEditor = RoutedApplicationReference(
        id: "com.example.cursor", name: "Cursor", bundlePath: cursor.path
    )
    app.settings.configurations[1].preferredCodeEditor = RoutedApplicationReference(
        id: "com.example.copy", name: "Code Copy", bundlePath: codeCopy.path
    )
    let work = app.settings.configurations[0], home = app.settings.configurations[1]

    func opened(_ address: String, in collection: DesktopConfiguration) throws -> String {
        let link = try require(URL(string: address), "expected a link")
        let editor = try require(editors.resolver.preferredEditor(for: link, in: collection), "expected an editor")
        let delivered = CodeEditorURLScheme.deliveryURL(for: link, editorSchemes: editor.schemes)
        return "\(editor.reference.name) \(try require(delivered, "expected an address").absoluteString)"
    }

    let file = "vscode://file/project/Main.swift:3"
    try expect(try opened(file, in: work) == "Cursor cursor://file/project/Main.swift:3", "files open in the editor of the collection")
    try expect(try opened(file, in: home) == "Code Copy \(file)", "each collection has its own")
    let signIn = "vscode://publisher.sign-in/done?code=1"
    try expect(try opened(signIn, in: work) == "Code \(signIn)", "Cursor cannot finish the sign-in of another editor")
    try expect(try opened(signIn, in: home) == "Code Copy \(signIn)", "the copy in this collection comes first")
    try expect(editors.resolver.automaticEditor(for: work) == nil, "without a choice, every link has its own editor")
    app.settings.switcherCollectionApps = [work.id.uuidString: [known(cursor.path, "Cursor")]]
    defer { app.settings.switcherCollectionApps = nil }
    try expect(editors.resolver.automaticEditor(for: work)?.reference.name == "Cursor", "an editor in the collection gets all")
    let other = "vscodium://publisher.sign-in/done"
    try expect(try opened(other, in: work) == "Cursor cursor://publisher.sign-in/done", "without its editor, the collection decides")
}

func testCopiesOfAnAppAreToldApart() throws {
    let titles = CollectionLinkApps.titles(for: [
        ("Firefox", URL(fileURLWithPath: "/Applications/Firefox.app")),
        ("Firefox", URL(fileURLWithPath: "/Applications/Firefox Study.app")),
        ("Chrome", URL(fileURLWithPath: "/Applications/Google Chrome.app")),
        ("Safari", URL(fileURLWithPath: "/Applications/Safari.app")),
        ("Safari", URL(fileURLWithPath: "/Volumes/Other/Safari.app"))
    ])
    try expect(
        titles == ["Firefox", "Firefox Study", "Chrome", "Safari (/Applications)", "Safari (/Volumes/Other)"],
        "every entry of the menu should be clear, got \(titles)"
    )
}

/// The Safari in Applications is only a link, and macOS names the real place.
func testALinkToAnAppIsTheSameApp() throws {
    let linkTypes = try FakeLinkTypes(ownSchemes: ["http", "https"])
    let browser = try linkTypes.install("Safari", identifier: "com.apple.Safari", schemes: ["http", "https"])
    let link = browser.deletingLastPathComponent().appendingPathComponent("Linked.app")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: browser)

    var work = DesktopConfiguration(id: UUID(), name: "Work", assignments: [:])
    work.preferredBrowser = LinkBrowserReference(id: "com.apple.Safari", name: "Safari", bundlePath: link.path)
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work])
    let resolver = LinkBrowserResolver(app: app, registry: linkTypes.registry)
    let browsers = resolver.availableBrowsers(for: work).map(\.launchURL.path)
    try expect(browsers.count == 1, "the menu should have one entry for the app and the link to it, got \(browsers)")
}
