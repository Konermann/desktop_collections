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

func testSettingsStoreScheduledSaveCoalescesAndClearsLoadError() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let settingsURL = root.appendingPathComponent("settings.json")
    let corruptData = Data("{ broken".utf8)
    try SecureLocalStorage.write(corruptData, to: settingsURL)

    let store = SettingsStore(url: settingsURL)
    var loaded = store.load(displays: [display("m1")])
    try expect(
        store.loadProblem != nil,
        "corrupt settings should record a load error description"
    )
    let untouchedData = try Data(contentsOf: settingsURL)
    try expect(
        untouchedData == corruptData,
        "loading corrupt settings should not overwrite the original file before an explicit save"
    )

    var first = loaded
    first.configurations[0].name = "First"
    var second = loaded
    second.configurations[0].name = "Second"

    store.scheduleSave(first, delay: 0.25)
    store.scheduleSave(second, delay: 0.25)
    try expect(store.flush(), "flushing coalesced scheduled saves should succeed")
    try expect(
        store.loadProblem == nil,
        "a successful flushed save should clear the prior load error description"
    )

    let reloadedAfterFlush = SettingsStore(url: settingsURL).load(displays: [display("m1")])
    try expect(
        reloadedAfterFlush.configurations[0].name == "Second",
        "coalesced flush should persist the latest scheduled snapshot"
    )

    loaded.configurations[0].name = "Third"
    let semaphore = DispatchSemaphore(value: 0)
    var asyncSucceeded = false
    store.scheduleSave(loaded, delay: 0.02) { succeeded in
        asyncSucceeded = succeeded
        semaphore.signal()
    }
    try expect(
        semaphore.wait(timeout: .now() + 2.0) == .success,
        "scheduled debounced save should complete asynchronously"
    )
    try expect(asyncSucceeded, "scheduled debounced save should succeed")

    let reloadedAfterAsync = SettingsStore(url: settingsURL).load(displays: [display("m1")])
    try expect(
        reloadedAfterAsync.configurations[0].name == "Third",
        "asynchronous debounced save should write the latest settings to disk"
    )
}

func testDamagedSettingsWithoutBackupAreNeverReplaced() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    // A folder that is not empty stands in the way of the backup.
    let settingsURL = root.appendingPathComponent("settings.json")
    let damagedData = Data("{ my collections".utf8)
    try SecureLocalStorage.write(damagedData, to: settingsURL)
    try SecureLocalStorage.prepareDirectory(root.appendingPathComponent("settings.invalid.json/locked"))
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o500],
        ofItemAtPath: root.appendingPathComponent("settings.invalid.json").path
    )

    let store = SettingsStore(url: settingsURL)
    let defaults = store.load(displays: [display("m1")])
    try expect(store.loadProblem?.contains("not saved") == true, "the user should learn that nothing is saved")
    try expect(!store.save(defaults), "defaults must not replace the only copy of the user's settings")
    let currentData = try Data(contentsOf: settingsURL)
    try expect(currentData == damagedData, "the damaged file should be untouched")

    try FileManager.default.removeItem(at: settingsURL)
    try expect(store.save(defaults), "saving should work again once the damaged file is gone")
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o700],
        ofItemAtPath: root.appendingPathComponent("settings.invalid.json").path
    )
}

func testUnknownChoicesFromNewerVersionsKeepTheCollections() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let id = UUID().uuidString
    let settingsURL = root.appendingPathComponent("settings.json")
    try SecureLocalStorage.write(Data("""
    {
      "configurations": [
        {"id": "\(id)", "name": "Work", "assignments": {"m1": 1}},
        {"id": "\(id)", "name": "Copy", "assignments": {"m1": 2}}
      ],
      "switcherEverywhereAppsDisplayMode": "floatingFromTheFuture",
      "disabledShortcuts": ["show", "teleport"]
    }
    """.utf8), to: settingsURL)

    let store = SettingsStore(url: settingsURL)
    let settings = store.load(displays: [display("m1")])
    try expect(store.loadProblem == nil, "an unknown choice should not make the file unreadable")
    try expect(settings.configurations.map(\.name) == ["Work", "Copy"], "all collections should survive")
    try expect(settings.switcherEverywhereAppsDisplayMode == nil, "an unknown display mode should fall back to the default")
    try expect(settings.disabledShortcuts == [.show], "known entries next to an unknown one should survive")
    try expect(
        Set(settings.configurations.map(\.id)).count == 2 && settings.configurations[0].id.uuidString == id,
        "a repeated collection ID should be replaced, because lookups by ID would crash"
    )
}
