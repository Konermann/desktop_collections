import Foundation

func testBrowsersAndFinderHaveOwnWindows() throws {
    let app = testApp
    let ownWindowApps = app.collectionWindowController.ownWindowApps
    let settings = app.settings
    let folder = AppPaths.support.appendingPathComponent("Own windows", isDirectory: true)
    defer {
        app.settings = settings
        app.switcherCoordinator.appIdentityService.parallShortcutAppsCache = nil
        try? FileManager.default.removeItem(at: folder)
    }

    let webPages: [String: Any] = ["CFBundleDocumentTypes": [["LSItemContentTypes": ["public.html"]]]]
    let olderWebPages: [String: Any] = ["CFBundleDocumentTypes": [["CFBundleTypeExtensions": ["HTML", "svg"]]]]
    func bundle(_ name: String, _ schemes: [String], _ info: [String: Any] = [:]) throws -> URL {
        let identifier = name == "Finder" ? "com.apple.finder" : "example.\(name)"
        return try makeApplicationBundle(name, identifier: identifier, schemes: schemes, info: info, in: folder)
    }
    let browser = try bundle("Browser", ["http", "https"], webPages)
    let olderBrowser = try bundle("Older", ["HTTPS"], olderWebPages)
    let player = try bundle("Player", ["https"])
    let editor = try bundle("Editor", ["editor"], webPages)
    let webApp = try bundle(
        "Web App", ["https"], webPages.merging(["CrAppModeShortcutID": "example"]) { $1 }
    )
    let finder = try bundle("Finder", ["file"])

    for (url, expected, reason) in [
        (browser, true, "a browser shows web pages"),
        (olderBrowser, true, "older browsers name their documents differently"),
        (finder, true, "files are needed in every collection"),
        (player, false, "a video player only accepts some web links"),
        (editor, false, "an editor also opens web pages, but no web links"),
        (webApp, false, "a web app is only one page")
    ] {
        try expect(ownWindowApps.contains(id: "example", launchURL: url) == expected, "\(url.lastPathComponent): \(reason)")
        try expect(ownWindowApps.contains(id: url.path, launchURL: nil) == expected, "the place on the disk is enough")
    }
    try expect(!ownWindowApps.contains(id: "example.gone", launchURL: nil), "an app that is gone opens no windows")

    // What the user decides counts more, also for the same app under another name.
    app.settings.switcherSharedWindowApps = [known(browser.path, "Browser")]
    app.settings.switcherWindowPerCollectionApps = [known(editor.path, "Editor")]
    try expect(!ownWindowApps.contains(id: "example.Browser", launchURL: browser), "the user turned it off")
    try expect(ownWindowApps.contains(id: "example.Editor", launchURL: editor), "the user turned it on")
    try expect(ownWindowApps.contains(id: "example.Older", launchURL: olderBrowser), "other browsers keep their windows")
    app.settings.switcherSharedWindowApps = nil
    try expect(ownWindowApps.contains(id: "example.Browser", launchURL: browser), "nothing of the old choice stays")

    // A copy only starts the original, so the original says what it is.
    let copy = try bundle("Copy", [])
    try FileManager.default.createDirectory(
        at: browser.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true
    )
    app.switcherCoordinator.appIdentityService.parallShortcutAppsCache = [ParallShortcutApp(
        bundleURL: copy,
        bundleID: "example.Copy",
        displayName: "Copy",
        targetBundleID: "example.Browser",
        executablePath: browser.appendingPathComponent("Contents/MacOS/Browser").path,
        homeDirectory: nil,
        dataStoragePath: nil,
        arguments: nil
    )]
    try expect(ownWindowApps.contains(id: "example.Copy", launchURL: copy), "a copy of a browser is a browser")
}

func testOwnWindowChoicesLeaveNoTrace() throws {
    let service = SettingsService()
    let browser = known("example.browser", "Browser")
    let notes = known("example.notes", "Notes")
    service.setSwitcherApplicationWindowPerCollection(browser, false)
    service.setSwitcherApplicationWindowPerCollection(notes, true)
    try expect(service.current.switcherSharedWindowApps == [browser], "browsers have own windows unless the user says no")
    try expect(service.current.switcherWindowPerCollectionApps == [notes], "other apps only have them if the user says so")
    service.setSwitcherApplicationWindowPerCollection(browser, true)
    try expect(service.current.switcherSharedWindowApps == nil, "an app is only in one of the two lists")
    for app in [browser, notes] {
        service.setSwitcherApplicationWindowPerCollection(app, nil)
    }
    try expect(service.current.switcherWindowPerCollectionApps == nil, "no empty list should stay in the file")
}
