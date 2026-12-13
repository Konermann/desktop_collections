import Foundation

func testSwitcherLaunchTargetPolicyRecognizesExtensionlessApplicationBundles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsLaunchTargetTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let extensionlessBundle = try makeLaunchTargetBundle(
        at: root.appendingPathComponent("Steam", isDirectory: true),
        packageType: "APPL",
        executableName: "steam_osx",
        createExecutable: true
    )
    let uppercaseBundle = root.appendingPathComponent("Legacy.APP", isDirectory: true)
    try FileManager.default.createDirectory(at: uppercaseBundle, withIntermediateDirectories: true)

    try expect(
        SwitcherLaunchTargetPolicy.strategy(for: extensionlessBundle) == .applicationBundle,
        "an extensionless APPL bundle with an executable must use application launching"
    )
    try expect(
        SwitcherLaunchTargetPolicy.strategy(for: uppercaseBundle) == .applicationBundle,
        "application suffix matching should remain case-insensitive"
    )
}

func testSwitcherLaunchTargetPolicyPrefersRegisteredApplicationForRuntimeBundles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsRegisteredLaunchTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let bundleIdentifier = "com.example.runtime-launcher"
    let runtimeBundle = try makeLaunchTargetBundle(
        at: root.appendingPathComponent("Runtime Payload", isDirectory: true),
        identifier: bundleIdentifier,
        packageType: "APPL",
        executableName: "runtime",
        createExecutable: true
    )
    let registeredBundle = try makeLaunchTargetBundle(
        at: root.appendingPathComponent("Registered.app", isDirectory: true),
        identifier: bundleIdentifier,
        packageType: "APPL",
        executableName: "registered",
        createExecutable: true
    )
    let resolution = SwitcherLaunchTargetPolicy.resolution(for: runtimeBundle) { identifier in
        identifier == bundleIdentifier ? registeredBundle : nil
    }
    let exactResolution = SwitcherLaunchTargetPolicy.resolution(for: registeredBundle) { _ in
        runtimeBundle
    }

    try expect(
        resolution == SwitcherLaunchTargetResolution(
            strategy: .applicationBundle,
            launchURL: registeredBundle
        ),
        "an extensionless runtime payload should launch through its registered application"
    )
    try expect(
        exactResolution.launchURL == registeredBundle,
        "an explicit .app path must not be replaced by a bundle-ID sibling"
    )
}

func testSwitcherLaunchTargetPolicyRejectsNonApplicationDirectories() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsInvalidLaunchTargetTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

    let ordinaryDirectory = root.appendingPathComponent("Ordinary Folder", isDirectory: true)
    try FileManager.default.createDirectory(at: ordinaryDirectory, withIntermediateDirectories: true)
    let pluginBundle = try makeLaunchTargetBundle(
        at: root.appendingPathComponent("Plugin", isDirectory: true),
        packageType: "BNDL",
        executableName: "plugin",
        createExecutable: true
    )
    let brokenApplication = try makeLaunchTargetBundle(
        at: root.appendingPathComponent("Broken Application", isDirectory: true),
        packageType: "APPL",
        executableName: "missing",
        createExecutable: false
    )
    let directoryExecutable = try makeLaunchTargetBundle(
        at: root.appendingPathComponent("Directory Executable", isDirectory: true),
        packageType: "APPL",
        executableName: ".",
        createExecutable: false
    )
    let document = root.appendingPathComponent("notes.txt")
    try Data("notes".utf8).write(to: document)

    for directory in [ordinaryDirectory, pluginBundle, brokenApplication, directoryExecutable] {
        try expect(
            SwitcherLaunchTargetPolicy.strategy(for: directory) == .invalidDirectory,
            "non-launchable directories must not fall through to Finder"
        )
    }
    try expect(
        SwitcherLaunchTargetPolicy.strategy(for: document) == .workspaceItem,
        "non-directory launch targets should retain generic workspace opening"
    )
}

private func makeLaunchTargetBundle(
    at bundleURL: URL,
    identifier: String? = nil,
    packageType: String,
    executableName: String,
    createExecutable: Bool
) throws -> URL {
    let contentsURL = bundleURL.appendingPathComponent("Contents", isDirectory: true)
    let executableDirectory = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
    try FileManager.default.createDirectory(at: executableDirectory, withIntermediateDirectories: true)
    let plist: [String: Any] = [
        "CFBundleExecutable": executableName,
        "CFBundleIdentifier": identifier ?? "com.example.\(UUID().uuidString)",
        "CFBundlePackageType": packageType
    ]
    let data = try PropertyListSerialization.data(
        fromPropertyList: plist,
        format: .xml,
        options: 0
    )
    try data.write(to: contentsURL.appendingPathComponent("Info.plist"), options: .atomic)
    if createExecutable {
        let executableURL = executableDirectory.appendingPathComponent(executableName)
        try Data("#!/bin/sh\n".utf8).write(to: executableURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: executableURL.path
        )
    }
    return bundleURL.standardizedFileURL
}
