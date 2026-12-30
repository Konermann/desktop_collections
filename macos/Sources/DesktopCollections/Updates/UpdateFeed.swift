import CryptoKit
import Foundation

struct AppVersion: Comparable, CustomStringConvertible {
    let numbers: [Int]

    /// Accepts `1.2.3` only. Versions such as `1.2.3-rc.1` are for testers, who install them by hand.
    init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        numbers = parts.compactMap { part in
            part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil
        }
        guard parts.count == 3, numbers.count == 3 else {
            return nil
        }
    }

    var description: String {
        numbers.map(String.init).joined(separator: ".")
    }

    static func < (left: AppVersion, right: AppVersion) -> Bool {
        left.numbers.lexicographicallyPrecedes(right.numbers)
    }
}

struct AvailableUpdate: Equatable {
    var version: AppVersion
    var page: URL
    var archive: UpdateFile
    var checksum: UpdateFile
}

struct UpdateFile: Equatable {
    var name: String
    var url: URL
    var size: Int
}

/// Reads the list of releases on GitHub. It contains the releases for macOS and Linux.
enum UpdateFeed {
    static let repository = "Konermann/desktop_collections"
    static let url = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=100")!
    static let maximumFeedSize = 8 * 1_048_576
    static let maximumArchiveSize = 100 * 1_048_576
    private static let maximumChecksumSize = 1_024

    private struct Release: Decodable {
        struct Asset: Decodable {
            var name: String
            var size: Int
            var browser_download_url: URL
        }

        var tag_name: String
        var draft: Bool
        var prerelease: Bool
        var html_url: URL
        var assets: [Asset]
    }

    /// The newest finished macOS release after `current`, if it has an archive and a checksum from this repository.
    static func newestUpdate(in feed: Data, after current: AppVersion) throws -> AvailableUpdate? {
        try JSONDecoder().decode([Release].self, from: feed)
            .filter { !$0.draft && !$0.prerelease }
            .compactMap(update)
            .filter { $0.version > current }
            .max { $0.version < $1.version }
    }

    private static func update(from release: Release) -> AvailableUpdate? {
        let prefix = "macos-v"
        guard release.tag_name.hasPrefix(prefix),
              let version = AppVersion(String(release.tag_name.dropFirst(prefix.count))) else {
            return nil
        }
        let name = "Desktop-Collections-macos-\(version)-arm64.zip"
        let page = "https://github.com/\(repository)/releases"
        guard let archive = release.assets.first(where: { $0.name == name }),
              let checksum = release.assets.first(where: { $0.name == "\(name).sha256" }),
              release.html_url.absoluteString == "\(page)/tag/\(release.tag_name)",
              archive.browser_download_url.absoluteString == "\(page)/download/\(release.tag_name)/\(name)",
              checksum.browser_download_url.absoluteString == "\(page)/download/\(release.tag_name)/\(name).sha256",
              (1...maximumArchiveSize).contains(archive.size),
              (1...maximumChecksumSize).contains(checksum.size) else {
            return nil
        }
        return AvailableUpdate(
            version: version,
            page: release.html_url,
            archive: UpdateFile(name: archive.name, url: archive.browser_download_url, size: archive.size),
            checksum: UpdateFile(name: checksum.name, url: checksum.browser_download_url, size: checksum.size)
        )
    }

    /// Whether `data` has the SHA-256 value that a checksum file (`<value>  <name>`) lists for `name`.
    static func matches(_ data: Data, name: String, checksumFile: Data) -> Bool {
        let parts = String(decoding: checksumFile, as: UTF8.self).split(whereSeparator: \.isWhitespace)
        guard parts.count == 2, parts[1] == name else {
            return false
        }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return parts[0].lowercased() == actual
    }
}
