import Foundation

func testProductDataMigration() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsMigrationTests-\(UUID().uuidString)", isDirectory: true)
    let supportRoot = root.appendingPathComponent("Application Support", isDirectory: true)
    let logsRoot = root.appendingPathComponent("Logs", isDirectory: true)
    let legacySupport = supportRoot.appendingPathComponent("SpaceSets", isDirectory: true)
    let legacyLogs = logsRoot.appendingPathComponent("SpaceSets", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    try FileManager.default.createDirectory(at: legacySupport, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: legacyLogs, withIntermediateDirectories: true)
    try Data("settings".utf8).write(to: legacySupport.appendingPathComponent("settings.json"))
    try Data("usage".utf8).write(to: legacySupport.appendingPathComponent("usage-statistics.json"))
    try Data("placement".utf8).write(to: legacyLogs.appendingPathComponent("window-placement.log"))

    let migratedCount = ProductDataMigration.migrateLegacyStorage(
        applicationSupportRoot: supportRoot,
        logsRoot: logsRoot
    )
    let currentSupport = supportRoot.appendingPathComponent("Desktop Collections", isDirectory: true)
    let currentLogs = logsRoot.appendingPathComponent("Desktop Collections", isDirectory: true)

    try expect(migratedCount == 3, "all legacy product data files should migrate")
    try expect(
        FileManager.default.fileExists(atPath: currentSupport.appendingPathComponent("settings.json").path),
        "settings should migrate to the renamed support directory"
    )
    try expect(
        FileManager.default.fileExists(atPath: currentSupport.appendingPathComponent("usage-statistics.json").path),
        "usage statistics should migrate to the renamed support directory"
    )
    try expect(
        FileManager.default.fileExists(atPath: currentLogs.appendingPathComponent("window-placement.log").path),
        "placement diagnostics should migrate to the renamed logs directory"
    )
    try expect(
        ProductDataMigration.migrateLegacyStorage(
            applicationSupportRoot: supportRoot,
            logsRoot: logsRoot
        ) == 0,
        "the migration should be idempotent"
    )
}
