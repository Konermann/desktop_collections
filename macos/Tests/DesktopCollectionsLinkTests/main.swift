import AppKit

// Opens real links and apps with the app's own code and checks what arrives in test apps. Run it with
// macos/scripts/check_links.sh.

struct TestFailure: Error, CustomStringConvertible {
    var description: String
}

let executable = URL(fileURLWithPath: CommandLine.arguments[1])
/// The real path, because that is what macOS hands to an app.
let folder = URL(fileURLWithPath: String(cString: realpath(CommandLine.arguments[2], nil)), isDirectory: true)
AppPaths.overrideDirectory = folder.appendingPathComponent("settings", isDirectory: true)
NSApplication.shared.setActivationPolicy(.prohibited)
// So that a crash does not take the results with it.
setvbuf(stdout, nil, _IOLBF, 0)

let app = AppCoordinator()
let web = ["http", "https"]
let workBrowser = try InstalledTestApp(name: "Work Browser", schemes: web, executable: executable, folder: folder)
let studyBrowser = try InstalledTestApp(name: "Study Browser", schemes: web, executable: executable, folder: folder)
let editor = try InstalledTestApp(name: "Test Editor", schemes: ["vscode"], executable: executable, folder: folder)
let otherEditor = try InstalledTestApp(name: "Other Editor", schemes: ["cursor"], executable: executable, folder: folder)
let secondBrowser = try InstalledTestApp(
    secondInstallationOf: workBrowser, name: "Second Browser", schemes: web, executable: executable, folder: folder
)
/// Apps that were copied with Parall.
let originals = [
    try InstalledTestApp(name: "Original Browser", schemes: web, executable: executable, folder: folder),
    try InstalledTestApp(name: "Original Editor", schemes: ["vscode"], executable: executable, folder: folder)
]
let browserCopy = try InstalledTestApp(
    parallCopyOf: originals[0], name: "Browser Copy", executable: executable, folder: folder
)
let editorCopy = try InstalledTestApp(
    parallCopyOf: originals[1], name: "Editor Copy", executable: executable, folder: folder
)
let passwordManager = try InstalledTestApp(
    name: "Password Manager", schemes: ["vault"], hidesInMenuBar: true, executable: executable, folder: folder
)
let webAppBrowser = try InstalledTestApp(name: "Web App Browser", schemes: web, executable: executable, folder: folder)
let testApps = [
    workBrowser, studyBrowser, editor, otherEditor, secondBrowser, browserCopy, editorCopy, passwordManager, webAppBrowser
] + originals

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
    work.preferredCodeEditor = reference(to: editor)
    var study = DesktopConfiguration(id: UUID(), name: "Study", assignments: [display: visibleDesktop + 100])
    study.preferredBrowser = reference(to: studyBrowser)
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work, study])
    // Otherwise the app would try to become the editor for VS Code links.
    app.settings.codeLinkRoutingEnabled = false
    app.switcherCoordinator.appIdentityCacheController.applicationFolders = [folder]
    app.linkRoutingController = LinkRoutingController(app: app, registry: registry(for: studyBrowser))
    app.codeLinkRoutingController = CodeLinkRoutingController(
        app: app,
        applicationResolver: app.routedApplicationResolver,
        deliveryService: app.applicationLinkDeliveryService,
        registry: registry(for: editor)
    )
}

/// A Mac on which one test app opens all links.
func registry(for testApp: InstalledTestApp) -> LinkTypeRegistry {
    LinkTypeRegistry(
        ownApplication: Bundle.main.bundleURL,
        defaultApplication: { _ in testApp.appURL },
        applications: { _ in [testApp.appURL] },
        register: { _ in },
        setDefaultApplication: { _, _, _ in fatalError("Tests never change the app for a link.") }
    )
}

func reference(to app: InstalledTestApp) -> RoutedApplicationReference {
    RoutedApplicationReference(id: app.bundleIdentifier, name: app.name, bundlePath: app.appURL.path)
}

/// Uses other settings for a step.
func with(_ change: (inout AppSettings) -> Void, _ step: () throws -> Void) rethrows {
    let settings = app.settings
    defer { app.settings = settings }
    change(&app.settings)
    try step()
}

/// Study has the visible desktop, as if a link had led there.
func onOtherDesktop(_ step: () throws -> Void) rethrows {
    try with({ settings in
        let assignments = settings.configurations.map(\.assignments)
        settings.configurations[0].assignments = assignments[1]
        settings.configurations[1].assignments = assignments[0]
    }, step)
}

/// Buttons work after a moment, so that a double click does not answer two messages.
func answer(_ title: String) throws {
    guard let button = app.linkAlertController.alert?.buttons.first(where: { $0.title == title }) else {
        throw TestFailure(description: "no message with the button \(title)")
    }
    try expect(!button.isEnabled, "a second click should not answer the message")
    wait(0.8)
    button.performClick(nil)
}

func open(_ urls: [URL], expecting expected: [String]? = nil, in target: InstalledTestApp) throws {
    testApps.forEach { $0.forget() }
    app.incomingURLCoordinator.handle(urls)
    try expectArrival(of: expected ?? urls.map(\.absoluteString), in: target)
}

func expectArrival(of expected: [String], in target: InstalledTestApp) throws {
    let deadline = Date().addingTimeInterval(15)
    while target.received.count < expected.count, Date() < deadline {
        wait(0.02)
    }
    // Long enough for a second copy of a link to show up.
    wait(0.3)
    for testApp in testApps where testApp.received != (testApp.name == target.name ? expected : []) {
        let received = testApps.filter { !$0.received.isEmpty }.map { "\($0.name): \($0.received)" }
        throw TestFailure(description: "\(target.name) should get \(expected), but this arrived: \(received)")
    }
}

/// Chooses the app in the switcher.
func choose(_ testApp: InstalledTestApp) {
    let switcher = app.switcherCoordinator
    switcher.discoveryController.runningApplications.refresh()
    switcher.transitionController.cancel()
    switcher.activationController.activateSwitcherItem(SwitcherItem(
        id: testApp.appURL.path, name: testApp.name, application: nil, launchURL: testApp.appURL, iconPath: nil
    ))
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
    ("links arrive while other apps start and quit", {
        let otherApps = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
            _ = try? Process.run(executable, arguments: ["--quit"])
        }
        defer { otherApps.invalidate() }
        try open((1...60).map { link("https://example.invalid/busy/\($0)") }, in: workBrowser)
    }),
    ("an editor link starts the editor of the collection", {
        try open([link("vscode://file/project/File.swift:10:2")], in: editor)
    }),
    ("an editor link changes its scheme for another editor", {
        try with({ $0.configurations[0].preferredCodeEditor = reference(to: otherEditor) }) {
            try open(
                [link("vscode://file/project/File.swift:10:2")],
                expecting: ["cursor://file/project/File.swift:10:2"],
                in: otherEditor
            )
        }
    }),
    ("the end of a sign-in reaches the editor that has started it", {
        try with({ $0.configurations[0].preferredCodeEditor = reference(to: otherEditor) }) {
            let signIn = link("vscode://publisher.extension/signed-in?code=3")
            try open([signIn], expecting: [], in: editor)
            try answer("Open")
            try expectArrival(of: [signIn.absoluteString], in: editor)
        }
    }),
    ("a link to an editor extension asks first", {
        let signIn = link("vscode://publisher.extension/signed-in?code=1")
        try open([signIn], expecting: [], in: editor)
        let buttons = app.linkAlertController.alert?.buttons ?? []
        try expect(buttons.map(\.title) == ["Open", "Cancel", "Copy Link"], "expected a question")
        try answer("Open")
        try expectArrival(of: [signIn.absoluteString], in: editor)
        try expect(!app.linkAlertController.isWaitingForUser, "the question should close")
    }),
    ("two questions are asked one after the other", {
        let links = (1...2).map { link("vscode://publisher.extension/signed-in?code=\($0)") }
        try open(links + [links[0]], expecting: [], in: editor)
        try answer("Open")
        try answer("Cancel")
        try expectArrival(of: [links[0].absoluteString], in: editor)
        try expect(!app.linkAlertController.isWaitingForUser, "the link that came twice should be asked about once")
    }),
    ("a refused link says why and does not hold up the next one", {
        let next = link("https://example.invalid/next")
        try open([link("https:///no-host"), next], expecting: [next.absoluteString], in: workBrowser)
        let buttons = app.linkAlertController.alert?.buttons ?? []
        try expect(buttons.map(\.title) == ["OK", "Copy Link"], "expected a message")
        try answer("OK")
    }),
    ("a link follows the visible desktop, not the collection chosen last", {
        try with({ $0.selectedConfigurationID = $0.configurations[1].id }) {
            try open([link("https://example.invalid/visible")], in: workBrowser)
        }
    }),
    ("links that arrive together stay together, even if the first one leads to another desktop", {
        let urls = (1...3).map { link("https://example.invalid/together/\($0)") }
        testApps.forEach { $0.forget() }
        app.incomingURLCoordinator.handle(urls)
        try onOtherDesktop {
            try expectArrival(of: urls.map(\.absoluteString), in: workBrowser)
        }
    }),
    ("this is also true for links that start the app", {
        let urls = (1...3).map { link("https://example.invalid/first/\($0)") }
        testApps.forEach { $0.forget() }
        let coordinator = IncomingURLCoordinator(app: app)
        coordinator.handle(urls)
        coordinator.prepareForRuntime()
        try onOtherDesktop {
            try expectArrival(of: urls.map(\.absoluteString), in: workBrowser)
        }
    }),
    ("a browser with a window for each collection gets a link there, not on the desktop that is visible by now", {
        let urls = (1...2).map { link("https://example.invalid/window/\($0)") }
        try with({ settings in
            settings.switcherWindowPerCollectionApps = [
                SwitcherKnownApp(id: workBrowser.bundleIdentifier, name: workBrowser.name)
            ]
        }) {
            testApps.forEach { $0.forget() }
            app.incomingURLCoordinator.handle(urls)
            app.settings.selectedConfigurationID = app.settings.configurations[1].id
            try onOtherDesktop {
                try expectArrival(of: urls.map(\.absoluteString), in: workBrowser)
                try expect(
                    app.settings.selectedConfigurationID == app.settings.configurations[0].id,
                    "the app should have gone back to Work"
                )
            }
        }
    }),
    ("two installations of the same browser are told apart", {
        try with({ $0.configurations[0].preferredBrowser = reference(to: secondBrowser) }) {
            try open([link("https://example.invalid/second/start")], in: secondBrowser)
            try open([link("https://example.invalid/second/running")], in: secondBrowser)
        }
        try open([link("https://example.invalid/first/running")], in: workBrowser)
    }),
    ("a browser copy made with Parall gets the link that starts it, and the next ones", {
        try with({ $0.configurations[0].preferredBrowser = reference(to: browserCopy) }) {
            try open((1...2).map { link("https://example.invalid/copy/\($0)") }, in: browserCopy)
            try open([link("https://example.invalid/copy/running"), try page("copy.html")], in: browserCopy)
        }
    }),
    ("a browser and its copy made with Parall get their own links while both are open", {
        for (browser, name) in [(originals[0], "original"), (browserCopy, "copy")] {
            try with({ $0.configurations[0].preferredBrowser = reference(to: browser) }) {
                try open([link("https://example.invalid/\(name)/first")], in: browser)
                try open([link("https://example.invalid/\(name)/second"), try page("\(name).html")], in: browser)
            }
        }
        try expect(originals[0].processes.count == 2, "each of them should run only once")
    }),
    ("an editor copy made with Parall gets the link that starts it", {
        try with({ $0.configurations[0].preferredCodeEditor = reference(to: editorCopy) }) {
            try open([link("vscode://file/project/Copy.swift:3")], in: editorCopy)
        }
    }),
    ("an app that starts hidden in the menu bar shows its window, and choosing it again starts no second one", {
        let entry = SwitcherKnownApp(id: passwordManager.appURL.path, name: passwordManager.name)
        try with({ $0.switcherCollectionApps = [AppCoordinator.switcherQuickAccessKey: [entry]] }) {
            testApps.forEach { $0.forget() }
            choose(passwordManager)
            try expectArrival(of: ["started", "opened again"], in: passwordManager)
            wait(2.5)
            testApps.forEach { $0.forget() }
            choose(passwordManager)
            try expectArrival(of: ["opened again"], in: passwordManager)
            try expect(passwordManager.processes.count == 1, "it should run only once")
        }
    }),
    ("a browser that runs without a window for its web apps gets the link, and starts no second time", {
        try with({ $0.configurations[0].preferredBrowser = reference(to: webAppBrowser) }) {
            try webAppBrowser.runWithoutWindow()
            try open([link("https://example.invalid/without-window")], in: webAppBrowser)
            try expect(webAppBrowser.processes.count == 1, "it should run only once")
        }
    }),
    ("an invisible copy that a tool controls gets no link, whether the browser runs or not", {
        try with({ $0.configurations[0].preferredBrowser = reference(to: webAppBrowser) }) {
            for state in ["running", "without-window", "not-running"] {
                if state != "running" {
                    // Test apps do not confirm the web page from before, and the app waits a moment for it.
                    wait(0.5)
                    webAppBrowser.quit()
                    wait(0.5)
                }
                if state == "without-window" {
                    try webAppBrowser.runWithoutWindow()
                }
                try webAppBrowser.runWithoutWindow(isControlledByTool: true)
                try open([link("https://example.invalid/not-for-the-tool/\(state)"), try page("tool.html")], in: webAppBrowser)
                try expect(webAppBrowser.processes.count == 2, "the browser itself should run once: \(state)")
            }
        }
    }),
    ("a copy that a tool controls gets no link either if macOS lists it like any other app", {
        try with({ $0.configurations[0].preferredBrowser = reference(to: webAppBrowser) }) {
            wait(0.5)
            webAppBrowser.quit()
            wait(0.5)
            try webAppBrowser.runWithOtherData(["--headless"])
            for state in ["not-running", "running"] {
                try open([link("https://example.invalid/listed/\(state)")], in: webAppBrowser)
                try expect(webAppBrowser.processes.count == 2, "the browser itself should run once: \(state)")
            }
        }
    }),
    ("of two open browsers, the one with the usual data gets the link", {
        try with({ $0.configurations[0].preferredBrowser = reference(to: webAppBrowser) }) {
            wait(0.5)
            webAppBrowser.quit()
            wait(0.5)
            try open([link("https://example.invalid/usual")], in: webAppBrowser)
            try webAppBrowser.runWithOtherData()
            for number in 1...3 {
                try open([link("https://example.invalid/usual/\(number)"), try page("usual.html")], in: webAppBrowser)
            }
            try expect(webAppBrowser.processes.count == 2, "the browser itself should run once")
        }
    }),
    ("an app starts although a tool controls an invisible copy of it", {
        webAppBrowser.quit()
        wait(0.5)
        try webAppBrowser.runWithoutWindow(isControlledByTool: true)
        choose(webAppBrowser)
        let deadline = Date().addingTimeInterval(10)
        while webAppBrowser.processes.count < 2, Date() < deadline {
            wait(0.1)
        }
        try expect(webAppBrowser.processes.contains { $0.activationPolicy == .regular }, "the app itself should run")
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
        DesktopCollectionsDebugLog.shared.clear()
        do {
            try step()
            print("PASS \(name)")
        } catch {
            failed += 1
            print("FAIL \(name)\n  \(error)\n\n\(DesktopCollectionsDebugLog.shared.read())")
        }
    }
} catch {
    failed += 1
    print("FAIL set up: \(error)")
}
print("DesktopCollectionsLinkTests: \(max(0, steps.count - failed)) of \(steps.count) passed")
exit(failed == 0 ? EXIT_SUCCESS : EXIT_FAILURE)
