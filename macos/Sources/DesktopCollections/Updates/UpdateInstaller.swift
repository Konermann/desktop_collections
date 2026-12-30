import Foundation
import Security

struct UpdateError: LocalizedError {
    var errorDescription: String?

    init(_ description: String) {
        errorDescription = description
    }
}

/// Downloads a release, checks it, and puts it in place of the running app.
struct UpdateInstaller {
    /// The app that gets replaced.
    var bundle: URL
    var session = UpdateInstaller.privateSession()
    /// Exists if Homebrew installed the app.
    var homebrewRecord = URL(fileURLWithPath: "/opt/homebrew/Caskroom/desktop-collections")

    /// Sends no cookies and nothing that identifies this Mac or the installed version.
    static func privateSession(protocolClasses: [AnyClass]? = nil) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpAdditionalHeaders = ["User-Agent": "DesktopCollections"]
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 600
        if let protocolClasses {
            configuration.protocolClasses = protocolClasses
        }
        return URLSession(configuration: configuration)
    }

    /// Why this copy cannot replace itself, or nil if it can.
    var obstacle: String? {
        let path = bundle.standardizedFileURL.path
        if FileManager.default.fileExists(atPath: homebrewRecord.path) {
            return "Homebrew manages this copy. Update it with: brew upgrade --cask desktop-collections"
        }
        if path.contains("/AppTranslocation/") || !path.hasSuffix(".app") {
            return "Move Desktop Collections to the Applications folder first."
        }
        if !FileManager.default.isWritableFile(atPath: path) ||
            !FileManager.default.isWritableFile(atPath: bundle.deletingLastPathComponent().path) {
            return "Your account cannot change \(bundle.deletingLastPathComponent().path)."
        }
        if (try? signerRequirement()) == nil {
            // Also protects the Accessibility permission, which macOS ties to the certificate.
            return "This copy was built without a certificate, so an update could not be verified."
        }
        return nil
    }

    func newestUpdate(after version: AppVersion) async throws -> AvailableUpdate? {
        let feed = try await download(UpdateFeed.url, limit: UpdateFeed.maximumFeedSize)
        return try UpdateFeed.newestUpdate(in: feed, after: version)
    }

    /// Returns the checked new app in a temporary folder next to the running one.
    func prepare(_ update: AvailableUpdate) async throws -> URL {
        let requirement = try signerRequirement()
        let checksum = try await download(update.checksum.url, limit: update.checksum.size)
        let archive = try await download(update.archive.url, limit: update.archive.size)
        guard UpdateFeed.matches(archive, name: update.archive.name, checksumFile: checksum) else {
            throw UpdateError("The downloaded update does not match its checksum.")
        }

        let folder = try FileManager.default.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: bundle,
            create: true
        )
        do {
            let archiveURL = folder.appendingPathComponent(update.archive.name)
            try archive.write(to: archiveURL)
            try unpack(archiveURL, into: folder)
            try FileManager.default.removeItem(at: archiveURL)
            let candidate = folder.appendingPathComponent("Desktop Collections.app")
            try check(candidate, version: update.version, requirement: requirement)
            return candidate
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// Swaps the apps in one step. The running app must restart right away, because macOS no longer
    /// recognizes it once its files have changed.
    func replaceApp(with candidate: URL) throws {
        try check(candidate, version: nil, requirement: signerRequirement())
        // Without this option the new app would keep the download mark of the old one,
        // and macOS could ask the user again whether to open it.
        _ = try FileManager.default.replaceItemAt(bundle, withItemAt: candidate, options: .usingNewMetadataOnly)
        try? FileManager.default.removeItem(at: candidate.deletingLastPathComponent())
    }

    private func download(_ url: URL, limit: Int) async throws -> Data {
        guard url.scheme == "https" else {
            throw UpdateError("Updates are loaded over HTTPS only.")
        }
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https" else {
            throw UpdateError("GitHub did not deliver the update information.")
        }
        guard response.expectedContentLength <= Int64(limit) else {
            throw UpdateError("The download is larger than expected.")
        }
        var data = Data()
        data.reserveCapacity(max(Int(response.expectedContentLength), 0))
        for try await byte in bytes {
            data.append(byte)
            guard data.count <= limit else {
                throw UpdateError("The download is larger than expected.")
            }
        }
        return data
    }

    private func unpack(_ archive: URL, into folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, folder.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError("The downloaded update could not be unpacked.")
        }
    }

    /// The new app must be the same app, have the announced version and come from the same signer.
    private func check(_ candidate: URL, version: AppVersion?, requirement: SecRequirement) throws {
        let type = try FileManager.default.attributesOfItem(atPath: candidate.path)[.type] as? FileAttributeType
        guard type == .typeDirectory else {
            throw UpdateError("The downloaded update is not an app.")
        }
        // Read directly: `Bundle` keeps what it has read once.
        let information = NSDictionary(contentsOf: candidate.appendingPathComponent("Contents/Info.plist"))
        let current = NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist"))
        guard let identifier = information?["CFBundleIdentifier"] as? String,
              identifier == current?["CFBundleIdentifier"] as? String else {
            throw UpdateError("The downloaded update is a different app.")
        }
        if let version, information?["CFBundleShortVersionString"] as? String != version.description {
            throw UpdateError("The downloaded update has an unexpected version.")
        }
        guard Self.isValid(try staticCode(at: candidate), requirement: requirement) else {
            throw UpdateError("The downloaded update is not signed by the maker of this copy.")
        }
    }

    /// What macOS requires of the next version so that it counts as the same app. Fails for a build
    /// without a certificate, because its only requirement is to be exactly this build.
    private func signerRequirement() throws -> SecRequirement {
        let code = try staticCode(at: bundle)
        var information: CFDictionary?
        var requirement: SecRequirement?
        guard SecCodeCopySigningInformation(
            code,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &information
        ) == errSecSuccess,
            let certificates = (information as? [CFString: Any])?[kSecCodeInfoCertificates] as? [SecCertificate],
            !certificates.isEmpty,
            SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess,
            let requirement,
            Self.isValid(code, requirement: requirement) else {
            throw UpdateError("The signature of this copy cannot be verified.")
        }
        return requirement
    }

    private func staticCode(at url: URL) throws -> SecStaticCode {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
            throw UpdateError("The signature of \(url.lastPathComponent) cannot be read.")
        }
        return code
    }

    private static func isValid(_ code: SecStaticCode, requirement: SecRequirement) -> Bool {
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }
}
