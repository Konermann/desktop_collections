import AppKit

/// A test browser or editor that macOS can start like any other app.
struct InstalledTestApp {
    let name: String
    let bundleIdentifier: String
    let appURL: URL
    private let logURL: URL

    /// - Parameter executable: The compiled `macos/Tests/TestApp`.
    init(name: String, schemes: [String], hidesInMenuBar: Bool = false, executable: URL, folder: URL) throws {
        var info: [String: Any] = ["CFBundleURLTypes": [["CFBundleURLSchemes": schemes]]]
        info["HidesInMenuBar"] = hidesInMenuBar ? true : nil
        // An identifier of its own, so that an app from an earlier test cannot take its place.
        try self.init(
            name: name,
            bundleIdentifier: "example.link-test-\(UUID().uuidString)",
            info: info,
            executable: executable,
            folder: folder
        )
    }

    /// The same app, installed a second time.
    init(secondInstallationOf original: InstalledTestApp, name: String, schemes: [String], executable: URL, folder: URL) throws {
        try self.init(
            name: name,
            bundleIdentifier: original.bundleIdentifier,
            info: ["CFBundleURLTypes": [["CFBundleURLSchemes": schemes]]],
            executable: executable,
            folder: folder
        )
    }

    /// A copy as Parall makes it: a small app that starts the original and declares no link types.
    init(parallCopyOf original: InstalledTestApp, name: String, executable: URL, folder: URL) throws {
        try self.init(
            name: name,
            bundleIdentifier: "example.link-test-\(UUID().uuidString)",
            info: [
                "LSUIElement": true,
                "ParallAppBundleId": original.bundleIdentifier,
                "ParallExecutable": original.appURL.appendingPathComponent("Contents/MacOS/TestApp").path
            ],
            executable: executable,
            folder: folder
        )
    }

    private init(name: String, bundleIdentifier: String, info: [String: Any], executable: URL, folder: URL) throws {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        appURL = folder.appendingPathComponent("\(name).app", isDirectory: true)
        logURL = folder.appendingPathComponent("\(name).log")

        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let programs = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: programs, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: executable, to: programs.appendingPathComponent("TestApp"))
        let info = info.merging([
            "CFBundleIdentifier": bundleIdentifier,
            "CFBundleName": name,
            "CFBundleExecutable": "TestApp",
            "CFBundlePackageType": "APPL"
        ]) { $1 }
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        try Self.run("/usr/bin/codesign", ["--sign", "-", "--force", appURL.path])
        LSRegisterURL(appURL as CFURL, true)
    }

    /// macOS writes the same place in two ways, depending on who has started the app.
    var processes: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.standardizedFileURL.path == appURL.standardizedFileURL.path
        }
    }

    /// Every address that arrived, in this order.
    var received: [String] {
        ((try? String(contentsOf: logURL, encoding: .utf8)) ?? "")
            .split(separator: "\n")
            .map(String.init)
    }

    func forget() {
        try? FileManager.default.removeItem(at: logURL)
    }

    /// Runs it without a Dock icon, as Chrome does for its web apps.
    /// - Parameter isControlledByTool: It has other data then, so it must not get the links of the user.
    func runWithoutWindow(isControlledByTool: Bool = false) throws {
        if isControlledByTool {
            try runWithOtherData(["--without-window", "--headless"])
        } else {
            try run(["--without-window"])
        }
    }

    /// Runs it as another browser next to the one of the user.
    func runWithOtherData(_ arguments: [String] = []) throws {
        try run(arguments + ["--user-data-dir=/data"], environment: ["TEST_APP_LOG": logURL.path + ".other"])
    }

    private func run(_ arguments: [String], environment: [String: String]? = nil) throws {
        let process = Process()
        process.executableURL = appURL.appendingPathComponent("Contents/MacOS/TestApp")
        process.arguments = arguments
        process.environment = environment ?? ProcessInfo.processInfo.environment
        let others = processes.count
        try process.run()
        let deadline = Date().addingTimeInterval(5)
        while processes.count == others, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    func quit() {
        processes.forEach { $0.forceTerminate() }
    }

    /// Ends the app and removes it from the ones that macOS offers for links.
    func remove() {
        quit()
        try? Self.run(
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
            ["-u", appURL.path]
        )
        try? FileManager.default.removeItem(at: appURL)
    }

    private static func run(_ program: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw TestFailure(description: "\(program) failed with status \(process.terminationStatus)")
        }
    }
}
