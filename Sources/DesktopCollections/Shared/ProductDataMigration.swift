import Foundation

enum ProductDataMigration {
    private static let currentDirectoryName = "Desktop Collections"
    private static let legacyDirectoryName = "SpaceSets"

    @discardableResult
    static func migrateLegacyStorage(
        applicationSupportRoot: URL? = nil,
        logsRoot: URL? = nil
    ) -> Int {
        let fileManager = FileManager.default
        let supportRoot = applicationSupportRoot ?? fileManager
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let defaultLogsRoot = fileManager
            .urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs", isDirectory: true)

        var migratedItems = 0
        migratedItems += migrateDirectory(
            from: supportRoot.appendingPathComponent(legacyDirectoryName, isDirectory: true),
            to: supportRoot.appendingPathComponent(currentDirectoryName, isDirectory: true),
            fileNames: [
                "settings.json",
                "settings.invalid.json",
                "usage-statistics.json",
                "usage-statistics.invalid.json",
                "debug.log"
            ]
        )
        migratedItems += migrateDirectory(
            from: (logsRoot ?? defaultLogsRoot)
                .appendingPathComponent(legacyDirectoryName, isDirectory: true),
            to: (logsRoot ?? defaultLogsRoot)
                .appendingPathComponent(currentDirectoryName, isDirectory: true),
            fileNames: ["window-placement.log"]
        )
        return migratedItems
    }

    private static func migrateDirectory(
        from source: URL,
        to destination: URL,
        fileNames: [String]
    ) -> Int {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: source.path) else {
            return 0
        }

        do {
            if !fileManager.fileExists(atPath: destination.path) {
                try fileManager.moveItem(at: source, to: destination)
                try secureMigratedDirectory(destination, fileNames: fileNames)
                return fileNames.reduce(into: 0) { count, fileName in
                    if fileManager.fileExists(
                        atPath: destination.appendingPathComponent(fileName).path
                    ) {
                        count += 1
                    }
                }
            }

            try SecureLocalStorage.prepareDirectory(destination)
            var migratedItems = 0
            for fileName in fileNames {
                let sourceFile = source.appendingPathComponent(fileName)
                let destinationFile = destination.appendingPathComponent(fileName)
                guard fileManager.fileExists(atPath: sourceFile.path),
                      !fileManager.fileExists(atPath: destinationFile.path) else {
                    continue
                }
                try fileManager.copyItem(at: sourceFile, to: destinationFile)
                try SecureLocalStorage.hardenFile(at: destinationFile)
                migratedItems += 1
            }
            return migratedItems
        } catch {
            NSLog(
                "Desktop Collections could not migrate data from %@: %@",
                source.path,
                error.localizedDescription
            )
            return 0
        }
    }

    private static func secureMigratedDirectory(
        _ directory: URL,
        fileNames: [String]
    ) throws {
        try SecureLocalStorage.prepareDirectory(directory)
        for fileName in fileNames {
            try SecureLocalStorage.hardenFile(at: directory.appendingPathComponent(fileName))
        }
    }
}
