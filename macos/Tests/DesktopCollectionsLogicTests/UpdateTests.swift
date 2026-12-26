import Foundation

func testUpdateFeedOffersTheNewestFinishedRelease() throws {
    let current = try require(AppVersion("0.9.0"), "Expected a version")
    try expect(AppVersion("0.10.0")! > current && AppVersion("1.0") == nil && AppVersion("1.0.0-rc.1") == nil,
               "Expected versions to compare by number and test versions to be ignored")

    let feed = try releaseFeed([
        githubRelease("macos-v0.9.1"),
        githubRelease("linux-v3.0.0"),
        githubRelease("macos-v0.10.0"),
        githubRelease("macos-v0.11.0", draft: true),
        githubRelease("macos-v0.12.0", prerelease: true),
        githubRelease("macos-v0.13.0-rc.1"),
        githubRelease("macos-v0.8.0")
    ])
    let update = try UpdateFeed.newestUpdate(in: feed, after: current)
    try expect(update?.version.description == "0.10.0", "Expected 0.10.0, received \(String(describing: update))")
    try expect(try UpdateFeed.newestUpdate(in: feed, after: AppVersion("0.10.0")!) == nil, "Expected no older or equal version")
}

func testUpdateFeedAcceptsFilesOfThisRepositoryOnly() throws {
    let current = try require(AppVersion("0.1.0"), "Expected a version")
    var withoutChecksum = githubRelease("macos-v0.2.0")
    withoutChecksum["assets"] = Array((withoutChecksum["assets"] as! [[String: Any]]).prefix(1))
    for untrusted in [
        githubRelease("macos-v0.2.0", host: "https://github.com/someone/else"),
        githubRelease("macos-v0.2.0", host: "http://github.com/\(UpdateFeed.repository)"),
        githubRelease("macos-v0.2.0", size: UpdateFeed.maximumArchiveSize + 1),
        withoutChecksum
    ] {
        try expect(try UpdateFeed.newestUpdate(in: releaseFeed([untrusted]), after: current) == nil, "Expected \(untrusted) to be ignored")
    }
}

func testUpdateChecksumMustMatch() throws {
    let data = Data("abc".utf8)
    let sum = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    try expect(UpdateFeed.matches(data, name: "a.zip", checksumFile: Data("\(sum)  a.zip\n".utf8)), "Expected the known SHA-256 value to match")
    for wrong in ["\(sum)  b.zip", "\(sum.dropLast())0  a.zip", sum, "", "\(sum)  a.zip  extra"] {
        try expect(!UpdateFeed.matches(data, name: "a.zip", checksumFile: Data(wrong.utf8)), "Expected '\(wrong)' not to match")
    }
}

func testAutomaticUpdatesAreOffByDefault() throws {
    var settings = SettingsReset.factorySettings(displays: [display("one")])
    try expect(settings.automaticUpdatesEnabled != true, "Expected new settings not to update automatically")
    try expect(!OnboardingChoices().installUpdates, "Expected the welcome window not to preselect updates")
    settings.automaticUpdatesEnabled = true
    SettingsReset.resetPreferences(&settings)
    try expect(settings.automaticUpdatesEnabled != true, "Expected a reset to turn updates off")
}

/// Goes through a whole update with small signed apps. The certificates live in a temporary home folder,
/// so the keychain of the person running the tests is not touched.
func testUpdatesReplaceOnlyTheSameAppOfTheSameSigner() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("desktop-collections-update-\(UUID().uuidString)")
    defer { try? files.removeItem(at: root) }
    let signer = try TestSigner(folder: root.appendingPathComponent("signer"))
    let installed = try signer.makeApp(in: root.appendingPathComponent("installed"), version: "1.0.0", signedBy: "Maker")
    try mark(installed, asDownloaded: true)

    var installer = UpdateInstaller(bundle: installed, session: UpdateInstaller.privateSession(protocolClasses: [FakeGitHub.self]))
    installer.homebrewRecord = root.appendingPathComponent("no-homebrew")
    try expect(installer.obstacle == nil, "Expected a signed copy to be replaceable: \(installer.obstacle ?? "")")

    func offer(_ app: URL, corrupt: Bool = false) throws -> AvailableUpdate {
        let archive = root.appendingPathComponent("\(UUID().uuidString).zip")
        try runTool("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, archive.path])
        return try FakeGitHub.publish("macos-v2.0.0", archive: Data(contentsOf: archive), corrupt: corrupt)
    }
    func expectRejection(_ update: AvailableUpdate, _ reason: String) throws {
        do {
            _ = try wait { try await installer.prepare(update) }
        } catch {
            try expect(error.localizedDescription.contains(reason), "Expected '\(reason)', received '\(error.localizedDescription)'")
            return
        }
        throw TestFailure(description: "Expected an update to be rejected: \(reason)")
    }

    let update = try signer.makeApp(in: root.appendingPathComponent("good"), version: "2.0.0", signedBy: "Maker")
    try expectRejection(offer(update, corrupt: true), "checksum")
    try expectRejection(offer(signer.makeApp(in: root.appendingPathComponent("stranger"), version: "2.0.0", signedBy: "Stranger")), "not signed by the maker")
    try expectRejection(offer(signer.makeApp(in: root.appendingPathComponent("unsigned"), version: "2.0.0", signedBy: "-")), "not signed by the maker")
    try expectRejection(offer(signer.makeApp(in: root.appendingPathComponent("other"), version: "2.0.0", identifier: "test.other", signedBy: "Maker")), "different app")
    try expectRejection(offer(signer.makeApp(in: root.appendingPathComponent("old"), version: "1.5.0", signedBy: "Maker")), "unexpected version")
    let changed = try signer.makeApp(in: root.appendingPathComponent("changed"), version: "2.0.0", signedBy: "Maker")
    try Data("changed".utf8).write(to: changed.appendingPathComponent("Contents/Resources/file.txt"))
    try expectRejection(offer(changed), "not signed by the maker")
    try expect(TestSigner.version(of: installed) == "1.0.0", "Expected rejected updates to leave the installed app alone")

    let good = try offer(update)
    let found = try wait { try await installer.newestUpdate(after: AppVersion("1.0.0")!) }
    try expect(found == good, "Expected the published release to be found")
    let candidate = try wait { try await installer.prepare(good) }
    let candidateFile = candidate.appendingPathComponent("Contents/Resources/file.txt")
    let original = try Data(contentsOf: candidateFile)
    try Data("changed later".utf8).write(to: candidateFile)
    do {
        try installer.replaceApp(with: candidate)
        throw TestFailure(description: "Expected an app that changed after the check to be rejected")
    } catch is UpdateError {}
    try original.write(to: candidateFile)

    try installer.replaceApp(with: candidate)
    try expect(TestSigner.version(of: installed) == "2.0.0", "Expected the new version to be installed")
    try expect(!files.fileExists(atPath: candidate.deletingLastPathComponent().path), "Expected no temporary files to remain")
    try expect(getxattr(installed.path, downloadMark, nil, 0, 0, 0) < 0, "Expected the new app not to inherit the download mark")
    try runTool("/usr/bin/codesign", ["--verify", "--strict", installed.path])

    let unsigned = try signer.makeApp(in: root.appendingPathComponent("adhoc"), version: "1.0.0", signedBy: "-")
    try expect(UpdateInstaller(bundle: unsigned, homebrewRecord: installer.homebrewRecord).obstacle?.contains("certificate") == true, "Expected an app without a certificate only to announce updates")
    try expect(UpdateInstaller(bundle: installed, homebrewRecord: root).obstacle?.contains("brew upgrade") == true, "Expected Homebrew to keep control over its copy")
    try expect(UpdateInstaller(bundle: URL(fileURLWithPath: "/System/Applications/Calculator.app"), homebrewRecord: installer.homebrewRecord).obstacle?.contains("cannot change") == true, "Expected protected folders to be recognized")
}

private let downloadMark = "com.apple.quarantine"

private func mark(_ app: URL, asDownloaded: Bool) throws {
    let value = Array("0081;00000000;Browser;".utf8)
    try expect(setxattr(app.path, downloadMark, value, value.count, 0, 0) == 0, "Expected the download mark to be set")
}

private func githubRelease(
    _ tag: String,
    draft: Bool = false,
    prerelease: Bool = false,
    host: String = "https://github.com/\(UpdateFeed.repository)",
    size: Int = 1_000
) -> [String: Any] {
    let version = tag.components(separatedBy: "-v")[1]
    let name = "Desktop-Collections-macos-\(version)-arm64.zip"
    return [
        "tag_name": tag, "draft": draft, "prerelease": prerelease, "html_url": "\(host)/releases/tag/\(tag)",
        "assets": [(name, size), ("\(name).sha256", 200)].map { name, size in
            ["name": name, "size": size, "browser_download_url": "\(host)/releases/download/\(tag)/\(name)"]
        }
    ]
}

private func releaseFeed(_ releases: [[String: Any]]) throws -> Data {
    try JSONSerialization.data(withJSONObject: releases)
}

/// Answers every request from memory, so the tests never use the network.
private final class FakeGitHub: URLProtocol {
    private static var responses: [URL: Data] = [:]

    static func publish(_ tag: String, archive: Data, corrupt: Bool) throws -> AvailableUpdate {
        let feed = try releaseFeed([githubRelease(tag, size: archive.count)])
        let update = try require(UpdateFeed.newestUpdate(in: feed, after: AppVersion("0.0.1")!), "Expected the test release to be valid")
        let sum = try runTool("/usr/bin/shasum", ["-a", "256"], input: archive).prefix(64)
        var published = archive
        if corrupt {
            published[published.count / 2] ^= 1
        }
        responses = [
            UpdateFeed.url: feed,
            update.archive.url: published,
            update.checksum.url: Data("\(sum)  \(update.archive.name)\n".utf8)
        ]
        return update
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let data = Self.responses[request.url!]
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(url: request.url!, statusCode: data == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!,
            cacheStoragePolicy: .notAllowed
        )
        client?.urlProtocol(self, didLoad: data ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }
}

private struct TestSigner {
    private let home: URL
    private let keychain: URL

    init(folder: URL) throws {
        home = folder
        keychain = folder.appendingPathComponent("test.keychain-db")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Library/Preferences"), withIntermediateDirectories: true)
        try security("create-keychain", "-p", "test", keychain.path)
        try security("list-keychains", "-d", "user", "-s", keychain.path)
        for name in ["Maker", "Stranger"] {
            let file = folder.appendingPathComponent(name).path
            let configuration = """
            [req]
            distinguished_name = name
            x509_extensions = usage
            prompt = no
            [name]
            CN = \(name)
            [usage]
            basicConstraints = critical,CA:false
            keyUsage = critical,digitalSignature
            extendedKeyUsage = critical,codeSigning
            """
            try Data(configuration.utf8).write(to: URL(fileURLWithPath: "\(file).conf"))
            try runTool("/usr/bin/openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-config", "\(file).conf", "-keyout", "\(file).key", "-out", "\(file).crt"])
            try runTool("/usr/bin/openssl", ["pkcs12", "-export", "-inkey", "\(file).key", "-in", "\(file).crt", "-out", "\(file).p12", "-passout", "pass:test"])
            try security("import", "\(file).p12", "-P", "test", "-A", "-f", "pkcs12", "-k", keychain.path)
        }
        try security("set-key-partition-list", "-S", "apple-tool:,apple:", "-k", "test", keychain.path)
    }

    func makeApp(in folder: URL, version: String, identifier: String = "test.app", signedBy name: String) throws -> URL {
        let app = folder.appendingPathComponent("Desktop Collections.app")
        for directory in ["MacOS", "Resources"] {
            try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/\(directory)"), withIntermediateDirectories: true)
        }
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: app.appendingPathComponent("Contents/MacOS/app"))
        try Data(version.utf8).write(to: app.appendingPathComponent("Contents/Resources/file.txt"))
        let information = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version, "CFBundleExecutable": "app", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: information, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        try runTool("/usr/bin/codesign", ["--force", "--timestamp=none", "--sign", name, app.path], home: home)
        return app
    }

    static func version(of app: URL) -> String? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
    }

    private func security(_ arguments: String...) throws {
        try runTool("/usr/bin/security", arguments, home: home)
    }
}

@discardableResult
private func runTool(_ path: String, _ arguments: [String], home: URL? = nil, input: Data? = nil) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    if let home {
        process.environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path]) { $1 }
    }
    let output = Pipe()
    let inputPipe = Pipe()
    process.standardOutput = output
    process.standardError = output
    process.standardInput = inputPipe
    try process.run()
    try inputPipe.fileHandleForWriting.write(contentsOf: input ?? Data())
    try inputPipe.fileHandleForWriting.close()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    try expect(process.terminationStatus == 0, "\(path) \(arguments.first ?? "") failed: \(text)")
    return text
}

private func wait<Value>(for work: @escaping () async throws -> Value) throws -> Value {
    let finished = DispatchSemaphore(value: 0)
    var result: Result<Value, Error>!
    Task.detached {
        do {
            result = .success(try await work())
        } catch {
            result = .failure(error)
        }
        finished.signal()
    }
    finished.wait()
    return try result.get()
}
