import Foundation

func testUsageStatisticsUsePseudonymousBoundedKeys() throws {
    let rawKey = "/ExampleHome/Applications/Private Browser.app"
    guard let fingerprint = UsageAppKey.fingerprint(for: rawKey) else {
        throw TestFailure(description: "expected a valid app fingerprint")
    }
    try expect(fingerprint.count == 64, "app fingerprints should use SHA-256")
    try expect(!fingerprint.contains("Private Browser"), "fingerprints must not expose app names or paths")
    try expect(UsageAppKey.isValidFingerprint(fingerprint), "generated fingerprints should pass validation")
    try expect(
        UsageAppKey.fingerprint(for: "__desktopcollections_runtime_pid__:42:\(rawKey)") == fingerprint,
        "runtime process identifiers should collapse to their stable app identity"
    )
    try expect(
        UsageAppKey.sanitizedDisplayName("  Private\n Browser  ") == "Private Browser",
        "persisted display names should remove control whitespace"
    )

    var archive = UsageStatisticsArchive()
    let now = Date()
    archive.record(fingerprint: fingerprint, displayName: "Private Browser", at: now)
    archive.record(fingerprint: fingerprint, displayName: "Private Browser", at: now)
    for index in 0..<300 {
        let key = UsageAppKey.fingerprint(for: "app-\(index)")!
        archive.record(fingerprint: key, displayName: "App \(index)", at: now)
    }
    let snapshot = archive.snapshot(now: now)
    try expect(snapshot.totalActivationCount == 302, "aggregate totals should survive per-app retention pruning")
    try expect(
        snapshot.trackedAppCount == SwitcherUsageSizingPolicy.maximumTrackedApps,
        "per-app statistics should remain bounded"
    )
    try expect(snapshot.topApps.first?.displayName == "Private Browser", "statistics should retain a safe display label")
}

func testUsageStatisticsLedgerSerializesConcurrentUpdates() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsUsageLedgerTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let url = root.appendingPathComponent("usage-statistics.json")
    let ledger = UsageStatisticsLedger(store: UsageStatisticsStore(url: url), saveDelay: 60)
    DispatchQueue.concurrentPerform(iterations: 120) { index in
        ledger.recordUsage(
            for: "/Applications/Test App \(index).app",
            displayName: "Test App \(index)",
            monotonicTime: TimeInterval(index + 1),
            date: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }
    ledger.flush()

    let snapshot = ledger.snapshot()
    try expect(snapshot.totalActivationCount == 120, "concurrent events should be serialized without lost updates")
    try expect(snapshot.trackedAppCount == 120, "concurrent app records should remain distinct")

    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
    try expect(mode & 0o777 == 0o600, "usage statistics should be readable only by the current user")

    let persistedText = String(decoding: try Data(contentsOf: url), as: UTF8.self)
    try expect(!persistedText.contains("/Applications/Test App"), "usage storage must not persist raw app paths")

    let reloaded = UsageStatisticsLedger(store: UsageStatisticsStore(url: url), saveDelay: 60)
    try expect(reloaded.snapshot().totalActivationCount == 120, "atomic usage storage should reload all flushed updates")
}

func testUsageStatisticsLedgerThrottlesAndClearsDeterministically() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsUsageThrottleTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let ledger = UsageStatisticsLedger(
        store: UsageStatisticsStore(url: root.appendingPathComponent("usage-statistics.json")),
        saveDelay: 60
    )
    ledger.recordUsage(for: "com.example.app", displayName: "Example", monotonicTime: 10)
    ledger.recordUsage(for: "com.example.app", displayName: "Example", monotonicTime: 10.5)
    ledger.recordUsage(for: "com.example.app", displayName: "Example", monotonicTime: 11.6)
    ledger.recordUsage(for: "com.example.app", displayName: "Example", monotonicTime: 9)
    ledger.flush()
    try expect(
        ledger.snapshot().totalActivationCount == 2,
        "monotonic throttling should reject rapid duplicates and out-of-order events"
    )

    ledger.recordUsage(for: "/Applications/Browser.app", displayName: "Browser", monotonicTime: 20)
    ledger.recordUsage(
        for: "local.parall.browser",
        displayName: "Browser Work",
        relatedRawKeys: ["/Applications/Browser.app"],
        monotonicTime: 20.1
    )
    ledger.flush()
    let mergedSnapshot = ledger.snapshot()
    try expect(mergedSnapshot.totalActivationCount == 3, "related activation aliases should count only once")
    try expect(mergedSnapshot.trackedAppCount == 2, "related app identities should merge into one statistics row")
    try expect(
        mergedSnapshot.topApps.contains { $0.displayName == "Browser Work" },
        "the stable switcher identity should supply the merged app name"
    )

    ledger.clear()
    let clearedSnapshot = ledger.snapshot()
    try expect(
        clearedSnapshot.totalActivationCount == 0 && clearedSnapshot.trackedAppCount == 0,
        "clearing statistics should synchronously remove all records"
    )
}

func testUsageStatisticsLedgerRemovesOneAppDeterministically() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsUsageRemovalTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let url = root.appendingPathComponent("usage-statistics.json")
    let ledger = UsageStatisticsLedger(store: UsageStatisticsStore(url: url), saveDelay: 60)
    ledger.recordUsage(for: "com.example.retired", displayName: "Retired", monotonicTime: 1)
    ledger.recordUsage(for: "com.example.kept", displayName: "Kept", monotonicTime: 1)

    let removedCount = ledger.removeStatistics(for: ["com.example.retired"])
    let snapshot = ledger.snapshot()

    try expect(removedCount == 1, "per-app removal should report the deleted statistics row")
    try expect(snapshot.trackedAppCount == 1, "per-app removal should retain only unrelated tracked apps")
    try expect(snapshot.topApps.map(\.displayName) == ["Kept"], "per-app removal should preserve unrelated app data")
    try expect(snapshot.totalActivationCount == 2, "aggregate lifetime activity should remain historical")

    let reloaded = UsageStatisticsLedger(store: UsageStatisticsStore(url: url), saveDelay: 60)
    let reloadedSnapshot = reloaded.snapshot()
    try expect(reloadedSnapshot.trackedAppCount == 1, "per-app removal should be persisted synchronously")
    try expect(reloadedSnapshot.topApps.map(\.displayName) == ["Kept"], "removed app must not return after reload")
    try expect(reloadedSnapshot.totalActivationCount == 2, "persisted aggregate history should remain intact")
}

func testUsageStatisticsLedgerHandlesCanonicalDuplicateKeys() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsUsageTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let store = UsageStatisticsStore(url: root.appendingPathComponent("usage.json"))
    let ledger = UsageStatisticsLedger(store: store, saveDelay: 0)
    let stableID = "com.example.editor"
    let firstRuntimeID = "__desktopcollections_runtime_pid__:101:\(stableID)"
    let secondRuntimeID = "__desktopcollections_runtime_pid__:202:\(stableID)"
    ledger.recordUsage(for: stableID, displayName: "Editor", monotonicTime: 1, date: Date(timeIntervalSince1970: 100))
    ledger.flush()

    let scores = ledger.sizingScores(for: [stableID, stableID, firstRuntimeID])
    let snapshot = ledger.snapshot(displayNamesByRawKey: [
        stableID: "Editor",
        firstRuntimeID: "Zed Editor",
        secondRuntimeID: "Alternate Editor"
    ])

    try expect(scores[stableID] == 1, "duplicate sizing keys should return the recorded score without trapping")
    try expect(scores[firstRuntimeID] == 1, "runtime aliases should reuse the stable app score")
    try expect(snapshot.topApps.first?.displayName == "Editor", "the exact stable identity should win over runtime aliases")

    let aliasOnlySnapshot = ledger.snapshot(displayNamesByRawKey: [
        firstRuntimeID: "Zed Editor",
        secondRuntimeID: "Alternate Editor"
    ])
    try expect(
        aliasOnlySnapshot.topApps.first?.displayName == "Alternate Editor",
        "runtime-only display aliases should still resolve deterministically"
    )
}
