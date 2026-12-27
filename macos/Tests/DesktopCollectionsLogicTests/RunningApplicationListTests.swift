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
