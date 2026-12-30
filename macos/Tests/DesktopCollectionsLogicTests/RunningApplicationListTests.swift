import AppKit

private let switcher = testApp.switcherCoordinator

private func menuBarApplication(_ url: URL, _ processIdentifier: pid_t) -> TestApplication {
    TestApplication(path: url.path, processIdentifier: processIdentifier, activationPolicy: .accessory)
}

private func runningProcesses() -> [pid_t] {
    // The arguments of a process say which copy it is.
    switcher.appIdentityService.processIdentityLineCache = [
        910_002: "", 910_003: "", 910_004: "example.vault-copy", 910_006: ""
    ]
    switcher.discoveryController.runningApplications.refresh()
    return switcher.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        .map(\.application.processIdentifier)
}

func testMenuBarAppsCountIfTheyAreInACollection() throws {
    let folder = AppPaths.support.appendingPathComponent("Menu bar", isDirectory: true)
    let mail = try makeApplicationBundle("Mail", identifier: "example.mail", schemes: [], in: folder)
    let vault = try makeApplicationBundle("Vault", identifier: "example.vault", schemes: [], in: folder)
    let copy = try makeApplicationBundle("Vault Copy", identifier: "example.vault-copy", schemes: [], in: folder)
    defer {
        runningTestApps = []
        testApp.settings.switcherCollectionApps = nil
        switcher.appIdentityCacheController.clearSwitcherAppIdentityCaches()
    }
    switcher.appIdentityService.parallShortcutAppsCache = [ParallShortcutApp(
        bundleURL: copy,
        bundleID: "example.vault-copy",
        displayName: "Vault Copy",
        targetBundleID: "example.vault",
        executablePath: vault.appendingPathComponent("Contents/MacOS/Vault").path
    )]
    switcher.appIdentityService.applicationURLByBundleID["example.vault"] = vault
    let choose = { (entry: SwitcherKnownApp?) in
        testApp.settings.switcherCollectionApps = entry.map { [AppCoordinator.switcherQuickAccessKey: [$0]] }
    }

    runningTestApps = [
        TestApplication(path: mail.path, processIdentifier: 910_001),
        menuBarApplication(vault, 910_002),
        menuBarApplication(vault, 910_003),
        menuBarApplication(vault, 910_004),
        menuBarApplication(copy, 910_005)
    ]
    try expect(runningProcesses() == [910_001], "nobody expects helpers from the menu bar in the switcher")

    choose(known(vault.path, "Vault"))
    try expect(runningProcesses() == [910_001, 910_002], "an app that runs twice in the menu bar needs one place")
    choose(known("example.vault-copy", "Vault Copy"))
    try expect(runningProcesses() == [910_001, 910_004], "a copy made with Parall is told from its original")

    choose(known(vault.path, "Vault"))
    runningTestApps.append(TestApplication(path: vault.path, processIdentifier: 910_006))
    try expect(runningProcesses() == [910_001, 910_006], "an app with a Dock icon comes first")
}

func testNobodyWatchesAnAppThatIsGone() throws {
    let editor = { TestApplication(path: "/Applications/Editor.app", processIdentifier: 910_010) }
    let list = RunningApplicationList()
    list.runningApplications = { [editor()] }
    try expect(list.current() == [editor()], "an app with a Dock icon belongs into the switcher")

    // macOS can report the end of an app with another object, so the one in the list is gone right away.
    list.remove([editor()])
    try expect(list.current().isEmpty, "the app has quit")
    try expect(TestApplication.lostWhileWatched == 0, "the list must stop watching an app before it lets go of it")
}

func testTheRealAppsStayOutOfTests() throws {
    func activate(_ path: String) {
        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            userInfo: [NSWorkspace.applicationUserInfoKey: TestApplication(path: path, processIdentifier: 910_020)]
        )
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    let list = RunningApplicationList()
    list.refresh()
    activate("/Applications/Private.app")
    try expect(list.current().contains { $0.processIdentifier == 910_020 }, "the app should notice an app that comes to the front")
    list.runningApplications = { [] }
    list.refresh()
    activate("/Applications/Private.app")
    try expect(list.current().isEmpty, "tests and pictures must not show what somebody uses on this Mac")
}

/// Runs a program that does nothing but has these arguments.
private func withProcess(_ arguments: [String], _ body: (pid_t) throws -> Void) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", "echo; read line", "browser"] + arguments
    // The program ends together with this pipe.
    let input = Pipe()
    let output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    try process.run()
    defer {
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
    }
    // This shell starts itself a second time, and nobody can read its arguments in between. It writes after that.
    _ = output.fileHandleForReading.availableData
    try body(process.processIdentifier)
}

func testABrowserThatAToolRunsWithoutAWindowIsNoOpenApp() throws {
    let path = "/Applications/Browser.app"
    let list = RunningApplicationList()
    func isOpen(_ arguments: [String]) throws -> Bool {
        var isListed = false
        try withProcess(arguments) { processIdentifier in
            // With a Dock icon, as macOS now and then says.
            list.runningApplications = { [TestApplication(path: path, processIdentifier: processIdentifier)] }
            list.refresh()
            isListed = !list.current().isEmpty
            list.remove(list.current())
        }
        return isListed
    }
    try expect(!isOpen(["--headless=new", "--user-data-dir=/data"]), "nobody can see it, so it must not take its place")
    try expect(isOpen(["--user-data-dir=/data"]), "a browser with other data has windows")
    try expect(isOpen([]), "expected the browser of the user")
}

func testOfTwoOpenBrowsersTheOneWithTheUsualDataIsMeant() throws {
    let folder = AppPaths.support.appendingPathComponent("Two browsers", isDirectory: true)
    let browser = try makeApplicationBundle("Browser", identifier: "example.browser", schemes: ["https"], in: folder)
    defer {
        runningTestApps = []
        switcher.discoveryController.runningApplications.refresh()
        switcher.appIdentityCacheController.clearSwitcherAppIdentityCaches()
    }
    switcher.appIdentityService.applicationURLByBundleID["example.browser"] = browser
    let resolver = testApp.routedApplicationResolver
    let target = try require(resolver.resolve(known(browser.path, "Browser")), "expected the browser")
    func processForLinks(_ processes: [pid_t]) -> pid_t? {
        runningTestApps = processes.map { TestApplication(path: browser.path, processIdentifier: $0) }
        switcher.discoveryController.runningApplications.refresh()
        return resolver.runningApplication(for: target)?.processIdentifier
    }
    try withProcess([]) { usual in
        try withProcess(["--user-data-dir=/data"]) { other in
            try expect(processForLinks([other, usual]) == usual, "links belong to the browser with the usual data")
            try expect(processForLinks([other]) == other, "a browser with other data is still better than a second one")
        }
    }
}

func testAProcessTellsHowItWasStarted() throws {
    let own = try require(ProcessArguments(processID: getpid()), "expected to know the own process")
    try expect(own.arguments == CommandLine.arguments, "expected the arguments, not the environment")
    let (name, value) = try require(ProcessInfo.processInfo.environment.first { $0.key == "PATH" }, "expected a path")
    try expect(own.line.contains("\(name)=\(value)"), "copies made with Parall can be told by their environment")
    try expect(ProcessArguments(processID: -1) == nil, "nothing is known about a process that is gone")

    let hasOwnData = { ProcessArguments.choosesOwnData(["browser"] + $0) }
    try expect(
        hasOwnData(["--user-data-dir=/data"]) && hasOwnData(["--profile", "/data"]) && hasOwnData(["--headless=new"]),
        "a browser that a tool controls is not the browser of the user"
    )
    try expect(
        !hasOwnData(["--no-startup-window", "--profile-directory=Default", "https://example.invalid/?--headless"]),
        "a browser that runs without a window for its web apps is the browser of the user"
    )
}

func testAppsThatStartHiddenAreAskedForTheirWindowOnce() throws {
    typealias Look = (hasDockIcon: Bool, isReady: Bool, hasWindow: Bool)
    func steps(_ looks: [Look]) -> [HiddenApplicationStart.Step] {
        var start = HiddenApplicationStart()
        return looks.map { start.next(hasDockIcon: $0.hasDockIcon, isReady: $0.isReady, hasWindow: $0.hasWindow) }
    }
    let starting: Look = (hasDockIcon: true, isReady: false, hasWindow: false)
    let withWindow: Look = (hasDockIcon: true, isReady: true, hasWindow: true)
    let hidden: Look = (hasDockIcon: false, isReady: true, hasWindow: false)

    try expect(
        steps([starting, withWindow, hidden, hidden]) == [.wait, .wait, .wait, .askForWindow],
        "a password manager shows its window for a moment before it hides in the menu bar"
    )
    try expect(
        steps([(hasDockIcon: false, isReady: false, hasWindow: false), hidden, withWindow, hidden]) ==
            [.wait, .wait, .wait, .wait],
        "an app that opens its window right now must not be asked for another one"
    )
    try expect(
        steps(Array(repeating: withWindow, count: 4)).last == .leaveAlone,
        "a window that somebody closes later must not come back"
    )
    let withoutWindow: Look = (hasDockIcon: true, isReady: true, hasWindow: false)
    let slow = steps(Array(repeating: withoutWindow, count: 60))
    try expect(
        slow.last == .leaveAlone && slow.dropLast().allSatisfy { $0 == .wait },
        "an app with a Dock icon decides itself when it shows a window"
    )
}
