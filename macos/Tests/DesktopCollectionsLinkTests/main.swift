import AppKit

// Opens real links with the app's own code and checks what arrives in test apps. Run it with
// macos/scripts/check_links.sh.

struct TestFailure: Error, CustomStringConvertible {
    var description: String
}

let executable = URL(fileURLWithPath: CommandLine.arguments[1])
/// The real path, because that is what macOS hands to an app.
let folder = URL(fileURLWithPath: String(cString: realpath(CommandLine.arguments[2], nil)), isDirectory: true)
AppPaths.overrideDirectory = folder.appendingPathComponent("settings", isDirectory: true)
NSApplication.shared.setActivationPolicy(.prohibited)

let app = AppCoordinator()
let web = ["http", "https"]
let workBrowser = try InstalledTestApp(name: "Work Browser", schemes: web, executable: executable, folder: folder)
let studyBrowser = try InstalledTestApp(name: "Study Browser", schemes: web, executable: executable, folder: folder)
let editor = try InstalledTestApp(name: "Test Editor", schemes: ["vscode"], executable: executable, folder: folder)
let testApps = [workBrowser, studyBrowser, editor]

/// Two collections with their own browser. Work has the desktop that is visible now.
func setUp() throws {
    app.spaceService.reloadDisplays()
    app.refreshDesktopSpaceCache()
    guard let display = app.spaceService.focusedDisplayID(),
          let visibleDesktop = app.spaceService.visibleDesktopNumbers()[display] else {
        throw TestFailure(description: "no desktop is visible")
    }
    // Without displays, no part of the app can switch a real desktop.
    app.displays = []

    var work = DesktopConfiguration(id: UUID(), name: "Work", assignments: [display: visibleDesktop])
    work.preferredBrowser = reference(to: workBrowser)
    work.preferredCodeEditor = RoutedApplicationReference(
        id: editor.bundleIdentifier, name: editor.name, bundlePath: editor.appURL.path
    )
    var study = DesktopConfiguration(id: UUID(), name: "Study", assignments: [display: visibleDesktop + 100])
    study.preferredBrowser = reference(to: studyBrowser)
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work, study])
    // Otherwise the app would try to become the editor for VS Code links.
    app.settings.codeLinkRoutingEnabled = false
    app.linkRoutingController.resolver.defaultBrowserURL = { studyBrowser.appURL }
}

func reference(to browser: InstalledTestApp) -> LinkBrowserReference {
    LinkBrowserReference(id: browser.bundleIdentifier, name: browser.name, bundlePath: browser.appURL.path)
}

func open(_ urls: [URL], expecting expected: [String]? = nil, in target: InstalledTestApp) throws {
    testApps.forEach { $0.forget() }
    app.incomingURLCoordinator.handle(urls)
    try expectArrival(of: expected ?? urls.map(\.absoluteString), in: target)
}

func expectArrival(of expected: [String], in target: InstalledTestApp) throws {
    let deadline = Date().addingTimeInterval(10)
    while target.received.count < expected.count, Date() < deadline {
        wait(0.02)
    }
    // Long enough for a second copy of a link to show up.
    wait(0.3)
    for testApp in testApps where testApp.received != (testApp.name == target.name ? expected : []) {
        throw TestFailure(description: "\(testApp.name) received \(testApp.received), \(target.name) should get \(expected)")
    }
}

func expect(_ condition: Bool, _ message: String) throws {
    guard condition else {
        throw TestFailure(description: message)
    }
}

func wait(_ seconds: TimeInterval) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

func link(_ address: String) -> URL {
    URL(string: address)!
}

func page(_ name: String) throws -> URL {
    let url = folder.appendingPathComponent(name)
    try Data("<h1>Page</h1>".utf8).write(to: url)
    return url
}

let steps: [(String, () throws -> Void)] = [
    ("while the welcome window is open, web links open in the previous browser", {
        app.incomingURLCoordinator.prepareForWelcomeWindow()
        try open([link("https://example.invalid/welcome")], in: studyBrowser)
    }),
    ("a link starts the browser", {
        app.incomingURLCoordinator.prepareForRuntime()
        try open([link("https://example.invalid/start?q=1#top")], in: workBrowser)
    }),
    ("a link reaches the running browser", {
        try open([link("https://example.invalid/running")], in: workBrowser)
    }),
    ("a web page on the disk opens in the browser", {
        try open([try page("page.html")], in: workBrowser)
    }),
    ("a file name may contain any character", {
        try open([try page("Übung #1 100% & mehr?.html")], in: workBrowser)
    }),
    ("many links arrive once and in order", {
        try open((1...8).map { link("https://example.invalid/\($0)") } + [try page("last.html")], in: workBrowser)
    }),
    ("an editor link starts the editor of the collection", {
        try open([link("vscode://file/project/File.swift:10:2")], in: editor)
    }),
    ("a link to an editor extension asks first", {
        let signIn = link("vscode://publisher.extension/signed-in?code=1")
        try open([signIn], expecting: [], in: editor)
        let buttons = app.linkAlertController.alert?.buttons ?? []
        try expect(buttons.map(\.title) == ["Open", "Cancel", "Copy Link"], "expected a question")
        buttons[0].performClick(nil)
        try expectArrival(of: [signIn.absoluteString], in: editor)
        try expect(app.linkAlertController.alert == nil, "the question should close")
    }),
    ("a refused link says why and does not hold up the next one", {
        let next = link("https://example.invalid/next")
        try open([link("https:///no-host"), next], expecting: [next.absoluteString], in: workBrowser)
        let buttons = app.linkAlertController.alert?.buttons ?? []
        try expect(buttons.map(\.title) == ["OK", "Copy Link"], "expected a message")
        buttons[0].performClick(nil)
    }),
    ("a link follows the visible desktop, not the collection chosen last", {
        app.settings.selectedConfigurationID = app.settings.configurations[1].id
        try open([link("https://example.invalid/visible")], in: workBrowser)
    }),
    ("links that arrive together stay together, even if the first one leads to another desktop", {
        let urls = (1...3).map { link("https://example.invalid/together/\($0)") }
        let assignments = app.settings.configurations.map(\.assignments)
        testApps.forEach { $0.forget() }
        app.incomingURLCoordinator.handle(urls)
        app.settings.configurations[0].assignments = assignments[1]
        app.settings.configurations[1].assignments = assignments[0]
        defer {
            app.settings.configurations[0].assignments = assignments[0]
            app.settings.configurations[1].assignments = assignments[1]
        }
        try expectArrival(of: urls.map(\.absoluteString), in: workBrowser)
    }),
    ("a browser that is gone is replaced", {
        workBrowser.remove()
        wait(0.5)
        try open([link("https://example.invalid/replaced")], in: studyBrowser)
    })
]

var failed = 0
do {
    defer { testApps.forEach { $0.remove() } }
    try setUp()
    for (name, step) in steps {
        do {
            try step()
            print("PASS \(name)")
        } catch {
            failed += 1
            print("FAIL \(name)\n  \(error)")
        }
    }
} catch {
    failed += 1
    print("FAIL set up: \(error)")
}
print("DesktopCollectionsLinkTests: \(max(0, steps.count - failed)) of \(steps.count) passed")
exit(failed == 0 ? EXIT_SUCCESS : EXIT_FAILURE)
