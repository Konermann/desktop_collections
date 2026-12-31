import Foundation

private let downloadMark = "com.apple.quarantine"

func testTheAppMovesFromItsDiskImage() throws {
    try withFolder { root in
        let shared = root.appendingPathComponent("Applications", isDirectory: true)
        let own = root.appendingPathComponent("home/Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let image = try makeApp(in: root.appendingPathComponent("image"), version: "0.10.0")
        let relocation = Relocation(bundle: image, folders: [shared, own])
        let target = shared.appendingPathComponent("Desktop Collections.app", isDirectory: true)

        try expect(relocation.nextStep == .move(to: target, replacing: nil), "Expected a first copy: \(relocation.nextStep)")
        try relocation.move(to: target)
        try expect(try version(of: target) == "0.10.0", "Expected the app in Applications")
        for file in ["", "/Contents/Info.plist"] {
            try expect(getxattr(target.path + file, downloadMark, nil, 0, 0, 0) < 0, "Expected no download mark on \(file)")
            try expect(getxattr(image.path + file, downloadMark, nil, 0, 0, 0) > 0, "Expected the disk image to stay as it is")
        }

        try expect(relocation.nextStep == .open(target), "Expected the same version not to be copied again: \(relocation.nextStep)")
        // Dragged with the Finder, or copied with another program.
        let dragged = "01c3", copied = "00c3"
        for (installed, mark, step) in [
            ("0.11.0", dragged, Relocation.Step.open(target)),
            ("0.11.0", copied, .open(target)),
            ("0.10.0", dragged, .open(target)),
            ("0.10.0", copied, .move(to: target, replacing: nil)),
            ("0.10.0-rc.1", dragged, .move(to: target, replacing: "0.10.0-rc.1")),
            ("0.9.9", dragged, .move(to: target, replacing: "0.9.9"))
        ] {
            try makeApp(in: shared, version: installed, mark: mark)
            try expect(relocation.nextStep == step, "Expected \(step) for \(installed) \(mark), received \(relocation.nextStep)")
        }
        try relocation.move(to: target)
        try expect(try version(of: target) == "0.10.0", "Expected the old version to be replaced")
        try expect(try FileManager.default.contentsOfDirectory(atPath: shared.path) == ["Desktop Collections.app"], "Expected nothing else in Applications")
    }
}

func testTheAppMovesToWhereTheAccountMayWrite() throws {
    try withFolder { root in
        let files = FileManager.default
        let shared = root.appendingPathComponent("Applications", isDirectory: true)
        let own = root.appendingPathComponent("home/Applications", isDirectory: true)
        try files.createDirectory(at: shared, withIntermediateDirectories: true)
        let relocation = Relocation(bundle: try makeApp(in: root.appendingPathComponent("image"), version: "2.0.0"), folders: [shared, own])
        let target = own.appendingPathComponent("Desktop Collections.app", isDirectory: true)

        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: shared.path)
        try expect(relocation.nextStep == .move(to: target, replacing: nil), "Expected the folder of the account: \(relocation.nextStep)")
        try relocation.move(to: target)
        try expect(try version(of: target) == "2.0.0", "Expected the folder of the account to be made")

        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shared.path)
        try makeApp(in: own, version: "1.0.0")
        try expect(relocation.nextStep == .move(to: target, replacing: "1.0.0"), "Expected no second copy: \(relocation.nextStep)")
    }
}

func testADifferentAppStaysInApplications() throws {
    try withFolder { root in
        let shared = root.appendingPathComponent("Applications", isDirectory: true)
        let stranger = try makeApp(in: shared, version: "1.0.0", identifier: "test.other")
        let relocation = Relocation(
            bundle: try makeApp(in: root.appendingPathComponent("image"), version: "2.0.0"),
            folders: [shared, root.appendingPathComponent("home", isDirectory: true)]
        )
        try expect(relocation.nextStep == .move(to: stranger, replacing: nil), "Expected it not to count: \(relocation.nextStep)")
        do {
            try relocation.move(to: stranger)
            throw TestFailure(description: "Expected a different app not to be replaced")
        } catch is UpdateError {}
        try expect(try version(of: stranger) == "1.0.0", "Expected the different app to stay")
    }
}

func testOnlyPlacesThatNobodyCanChangeCallForAMove() throws {
    try withFolder { root in
        try expect(!Relocation(bundle: try makeApp(in: root, version: "1.0.0")).isNeeded, "Expected a normal folder to be fine")
        let translocated = URL(fileURLWithPath: "/private/var/folders/ab/cd/T/AppTranslocation/1234/d/Desktop Collections.app")
        try expect(Relocation(bundle: translocated).isNeeded, "Expected a fresh download to be recognized")

        // Neither the Finder nor the desktop shows this disk image.
        let image = root.appendingPathComponent("image.dmg"), volume = root.appendingPathComponent("volume", isDirectory: true)
        try runTool("/usr/bin/hdiutil", ["create", "-quiet", "-srcfolder", root.path, "-format", "UDZO", image.path])
        try runTool("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-noautoopen", "-mountpoint", volume.path, image.path])
        defer { _ = try? runTool("/usr/bin/hdiutil", ["detach", "-quiet", "-force", volume.path]) }
        let app = volume.appendingPathComponent("Desktop Collections.app", isDirectory: true)
        try expect(try version(of: app) == "1.0.0" && Relocation(bundle: app).isNeeded, "Expected a disk image to be recognized")
    }
}

private func withFolder(_ body: (URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("desktop-collections-move-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try body(root)
}

/// Looks like an app from a browser. Replaces one that is there already.
@discardableResult
private func makeApp(in folder: URL, version: String, identifier: String = "test.app", mark: String = "0083") throws -> URL {
    let app = folder.appendingPathComponent("Desktop Collections.app", isDirectory: true)
    try? FileManager.default.removeItem(at: app)
    try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
    let information: NSDictionary = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version]
    let file = app.appendingPathComponent("Contents/Info.plist")
    try information.write(to: file)
    let mark = Array("\(mark);00000000;Browser;".utf8)
    for path in [app.path, file.path] {
        try expect(setxattr(path, downloadMark, mark, mark.count, 0, 0) == 0, "Expected the download mark to be set")
    }
    return app
}

private func version(of app: URL) throws -> String? {
    NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
}
