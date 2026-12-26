import AppKit

/// A test browser or editor that macOS can start like any other app.
struct InstalledTestApp {
    let name: String
    let bundleIdentifier: String
    let appURL: URL
    private let logURL: URL

    /// - Parameter executable: The compiled `macos/Tests/TestApp`.
    init(name: String, schemes: [String], executable: URL, folder: URL) throws {
        self.name = name
        // With a second copy from another test, the app would have to ask for a permission.
        bundleIdentifier = "example.link-test-\(UUID().uuidString)"
        appURL = folder.appendingPathComponent("\(name).app", isDirectory: true)
        logURL = folder.appendingPathComponent("\(name).log")

        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let programs = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: programs, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: executable, to: programs.appendingPathComponent("TestApp"))
        let info: [String: Any] = [
            "CFBundleIdentifier": bundleIdentifier,
            "CFBundleName": name,
            "CFBundleExecutable": "TestApp",
            "CFBundlePackageType": "APPL",
            "CFBundleURLTypes": [["CFBundleURLSchemes": schemes]]
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        try Self.run("/usr/bin/codesign", ["--sign", "-", "--force", appURL.path])
        LSRegisterURL(appURL as CFURL, true)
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

    /// Ends the app and removes it from the ones that macOS offers for links.
    func remove() {
        for application in NSWorkspace.shared.runningApplications where application.bundleURL?.path == appURL.path {
            application.forceTerminate()
        }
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
