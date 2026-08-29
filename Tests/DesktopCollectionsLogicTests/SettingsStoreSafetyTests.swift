import Foundation

func testInvalidSettingsArePreserved() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let settingsURL = root.appendingPathComponent("settings.json")
    let invalidData = Data("{ definitely-not-json".utf8)
    try SecureLocalStorage.write(invalidData, to: settingsURL)

    let settings = SettingsStore(url: settingsURL).load(displays: [display("m1")])
    let recoveryURL = root.appendingPathComponent("settings.invalid.json")
    let recoveredData = try Data(contentsOf: recoveryURL)
    let recoveryAttributes = try FileManager.default.attributesOfItem(atPath: recoveryURL.path)
    let recoveryMode = (recoveryAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0

    try expect(!settings.configurations.isEmpty, "invalid settings should fall back to defaults")
    try expect(recoveredData == invalidData, "invalid settings should be preserved for recovery")
    try expect(recoveryMode & 0o777 == 0o600, "recovered settings should remain private")
}

func testOversizedSettingsRecoveryIsLosslessAndWritesStayBounded() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let settingsURL = root.appendingPathComponent("settings.json")
    let oversizedData = Data(repeating: 65, count: Int(SettingsStore.maximumFileBytes) + 1)
    try SecureLocalStorage.write(oversizedData, to: settingsURL)

    let store = SettingsStore(url: settingsURL)
    let settings = store.load(displays: [display("m1")])
    let recoveryData = try Data(contentsOf: root.appendingPathComponent("settings.invalid.json"))

    try expect(!settings.configurations.isEmpty, "oversized settings should safely fall back to defaults")
    try expect(
        recoveryData == oversizedData,
        "oversized settings recovery should preserve the complete original without loading it into memory"
    )
    try expect(
        !FileManager.default.fileExists(atPath: settingsURL.path),
        "the invalid original should be moved aside before defaults are saved"
    )

    try expect(store.save(settings), "valid fallback settings should remain writable")
    let validData = try Data(contentsOf: settingsURL)
    var oversizedSettings = settings
    oversizedSettings.configurations[0].name = String(
        repeating: "x",
        count: Int(SettingsStore.maximumFileBytes) + 1
    )
    try expect(!store.save(oversizedSettings), "app-generated settings beyond the read limit should be rejected")
    let retainedValidData = try Data(contentsOf: settingsURL)
    try expect(
        retainedValidData == validData,
        "rejecting an oversized save should leave the previous valid settings file intact"
    )
}
