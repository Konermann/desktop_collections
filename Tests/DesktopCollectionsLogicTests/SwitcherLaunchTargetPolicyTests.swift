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
    packageType: String,
    executableName: String,
    createExecutable: Bool
) throws -> URL {
    let contentsURL = bundleURL.appendingPathComponent("Contents", isDirectory: true)
    let executableDirectory = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
    try FileManager.default.createDirectory(at: executableDirectory, withIntermediateDirectories: true)
    let plist: [String: Any] = [
        "CFBundleExecutable": executableName,
        "CFBundleIdentifier": "com.example.\(UUID().uuidString)",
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
