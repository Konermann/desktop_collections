import Foundation

struct ApplicationBundleMetadata {
    private static let maximumInfoPlistBytes: UInt64 = 4_194_304

    var bundleIdentifier: String?
    var packageType: String?
    var executableName: String?

    static func load(from applicationURL: URL) -> ApplicationBundleMetadata? {
        let infoPlistURL = applicationURL
            .standardizedFileURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist")
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: infoPlistURL.path),
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              size <= maximumInfoPlistBytes,
              let data = try? Data(contentsOf: infoPlistURL, options: .mappedIfSafe),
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
