import Foundation

struct ApplicationBundleMetadata {
    private static let maximumInfoPlistBytes = 4_194_304
    private static let known = NSCache<NSString, KnownMetadata>()

    var bundleIdentifier: String?
    var packageType: String?
    var executableName: String?

    /// Only reads the file if it has changed since the last time. One look at the links asks for the same apps many times.
    static func load(from applicationURL: URL) -> ApplicationBundleMetadata? {
        let infoPlistURL = applicationURL
            .standardizedFileURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist")
        let path = infoPlistURL.path as NSString
        guard let version = FileVersion(infoPlistURL), version.size <= maximumInfoPlistBytes else {
            return nil
        }
        if let known = known.object(forKey: path), known.version == version {
            return known.metadata
        }
        let metadata = read(infoPlistURL)
        known.setObject(KnownMetadata(version: version, metadata: metadata), forKey: path)
        return metadata
    }

    private static func read(_ infoPlistURL: URL) -> ApplicationBundleMetadata? {
        guard let data = try? Data(contentsOf: infoPlistURL, options: .mappedIfSafe),
              let info = try? PropertyListSerialization.propertyList(
                  from: data,
                  options: [],
                  format: nil
              ) as? [String: Any] else {
            return nil
        }
        return ApplicationBundleMetadata(
            bundleIdentifier: nonEmptyString(info["CFBundleIdentifier"]),
            packageType: nonEmptyString(info["CFBundlePackageType"]),
            executableName: nonEmptyString(info["CFBundleExecutable"])
        )
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let string = value as? String else {
            return nil
        }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private final class KnownMetadata {
    let version: FileVersion
    let metadata: ApplicationBundleMetadata?

    init(version: FileVersion, metadata: ApplicationBundleMetadata?) {
        self.version = version
        self.metadata = metadata
    }
}

/// Differs as soon as somebody replaces a file or writes into it, even if its date stays the same.
private struct FileVersion: Equatable {
    let size: Int
    private let device: dev_t
    private let number: ino_t
    private let changeSeconds: Int
    private let changeNanoseconds: Int

    init?(_ url: URL) {
        var info = stat()
        guard stat(url.path, &info) == 0 else {
            return nil
        }
        size = Int(info.st_size)
        device = info.st_dev
        number = info.st_ino
        changeSeconds = info.st_ctimespec.tv_sec
        changeNanoseconds = info.st_ctimespec.tv_nsec
    }
}

enum ApplicationBundlePolicy {
    static func bundleIdentifier(at applicationURL: URL) -> String? {
        ApplicationBundleMetadata.load(from: applicationURL)?.bundleIdentifier
    }

    static func isLaunchableApplication(at applicationURL: URL) -> Bool {
        let applicationURL = applicationURL.standardizedFileURL
        if applicationURL.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
            return true
        }

        guard let metadata = ApplicationBundleMetadata.load(from: applicationURL),
              metadata.packageType?.uppercased() == "APPL",
              let executableName = metadata.executableName,
              executableName != ".",
              executableName != "..",
              executableName == (executableName as NSString).lastPathComponent else {
            return false
        }
        let executableURL = applicationURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("MacOS", isDirectory: true)
            .appendingPathComponent(executableName)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: executableURL.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: executableURL.path)
    }
}
