import Foundation

final class UsageStatisticsStore {
    static let maximumFileBytes: UInt64 = 1_048_576

    let url: URL

    init(url: URL) {
        self.url = url
    }

    func load() -> UsageStatisticsArchive {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return UsageStatisticsArchive()
        }

        do {
            try SecureLocalStorage.prepareDirectory(url.deletingLastPathComponent())
            try SecureLocalStorage.hardenFile(at: url)
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
            guard size <= Self.maximumFileBytes else {
                throw UsageStatisticsStoreError.fileTooLarge
            }

            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            var archive = try Self.decoder().decode(UsageStatisticsArchive.self, from: data)
            guard archive.schemaVersion == UsageStatisticsArchive.currentSchemaVersion else {
                throw UsageStatisticsStoreError.unsupportedSchema
            }
            archive.normalize()
            return archive
        } catch {
            preserveInvalidArchive(error: error)
            return UsageStatisticsArchive()
        }
    }

    func save(_ archive: UsageStatisticsArchive) throws {
        var normalizedArchive = archive
        normalizedArchive.normalize()
        let data = try Self.encoder().encode(normalizedArchive)
        guard data.count <= Self.maximumFileBytes else {
            throw UsageStatisticsStoreError.fileTooLarge
        }
        try SecureLocalStorage.write(data, to: url)
    }

    private func preserveInvalidArchive(error: Error) {
        let recoveryURL = url.deletingLastPathComponent()
            .appendingPathComponent("usage-statistics.invalid.json")
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let boundedData = try handle.read(upToCount: Int(Self.maximumFileBytes)) ?? Data()
            try SecureLocalStorage.write(boundedData, to: recoveryURL)
            NSLog(
                "Desktop Collections usage statistics were invalid and preserved at \(recoveryURL.path): " +
                    error.localizedDescription
            )
        } catch let preservationError {
            NSLog(
                "Desktop Collections usage statistics were invalid (\(error.localizedDescription)) and could not be preserved: " +
                    preservationError.localizedDescription
            )
        }
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

private enum UsageStatisticsStoreError: LocalizedError {
    case fileTooLarge
    case unsupportedSchema

    var errorDescription: String? {
        switch self {
        case .fileTooLarge:
            return "The usage statistics file exceeds its size limit."
        case .unsupportedSchema:
            return "The usage statistics file uses an unsupported schema."
        }
    }
}
