import AppKit
import Foundation

struct TestFailure: Error, CustomStringConvertible {
    var description: String
}

struct TestSuite {
    /// Only the tests with these words in their name. Without any, all of them run.
    private let words = CommandLine.arguments.dropFirst().joined(separator: " ")
    private var passed = 0, failed = 0

    /// Goes on after a failure, so that one run shows all of them.
    mutating func run(_ name: String, _ test: () throws -> Void) throws {
        guard words.isEmpty || name.contains(words) else {
            return
        }
        do {
            try test()
            passed += 1
            print("PASS \(name)")
        } catch {
            failed += 1
            print("FAIL \(name): \(error)")
        }
    }

    func finish() throws {
        print("DesktopCollectionsLogicTests: \(passed) passed, \(failed) failed")
        try expect(failed == 0, "Look for FAIL above.")
    }
}

func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else {
        throw TestFailure(description: message)
    }
}

func require<Value>(_ value: Value?, _ message: String) throws -> Value {
    guard let value else {
        throw TestFailure(description: message)
    }
    return value
}

func expectThrows<Failure: Error & Equatable>(
    _ expected: Failure,
    _ operation: () throws -> Void
) throws {
    do {
        try operation()
        throw TestFailure(description: "Expected \(expected) to be thrown")
    } catch let error as Failure {
        try expect(error == expected, "Expected \(expected), received \(error)")
    }
}

/// A clock that only moves when a test waits, so a slow computer changes nothing.
final class TestClock {
    private(set) var now: TimeInterval = 1000
    private var plans: [(time: TimeInterval, work: DispatchWorkItem)] = []

    func plan(after seconds: TimeInterval, _ work: DispatchWorkItem) {
        plans.append((now + seconds, work))
    }

    func wait(_ seconds: TimeInterval) {
        let end = now + seconds
        while let next = plans.indices.min(by: { plans[$0].time < plans[$1].time }), plans[next].time <= end {
            let plan = plans.remove(at: next)
            now = plan.time
            plan.work.perform()
        }
        now = end
    }
}

/// Lives as long as the tests, like the real one, because its parts refer to it without keeping it alive.
let testApp: AppCoordinator = {
    let app = AppCoordinator()
    app.switcherCoordinator.discoveryController.runningApplications.runningApplications = { runningTestApps }
    app.switcherCoordinator.appIdentityCacheController.applicationFolders = []
    app.missingSetup.hasAccess = { true }
    return app
}()

/// What runs in the tests, instead of the apps on this Mac.
var runningTestApps: [NSRunningApplication] = []

/// Stands in for a running app.
final class TestApplication: NSRunningApplication, @unchecked Sendable {
    /// How many went away while somebody still watched them. AppKit crashes later if this happens to a real one.
    private(set) static var lostWhileWatched = 0
    private let path: String
    private let testProcessIdentifier: pid_t
    private let testActivationPolicy: NSApplication.ActivationPolicy
    private let testBundleIdentifier: String?
    private var watchers = 0

    init(
        path: String,
        processIdentifier: pid_t,
        activationPolicy: NSApplication.ActivationPolicy = .regular,
        bundleIdentifier: String? = nil
    ) {
        self.path = path
        testBundleIdentifier = bundleIdentifier
        testProcessIdentifier = processIdentifier
        testActivationPolicy = activationPolicy
        super.init()
    }

    deinit {
        Self.lostWhileWatched += watchers > 0 ? 1 : 0
    }

    // AppKit knows nothing about an app that does not really run.
    override func addObserver(
        _ observer: NSObject, forKeyPath keyPath: String, options: NSKeyValueObservingOptions, context: UnsafeMutableRawPointer?
    ) {
        watchers += 1
    }

    override func removeObserver(_ observer: NSObject, forKeyPath keyPath: String, context: UnsafeMutableRawPointer?) {
        watchers -= 1
    }

    override var processIdentifier: pid_t { testProcessIdentifier }
    override var bundleURL: URL? { URL(fileURLWithPath: path) }
    override var bundleIdentifier: String? { testBundleIdentifier }
    override var executableURL: URL? { nil }
    override var localizedName: String? { nil }
    override var isTerminated: Bool { false }
    override var activationPolicy: NSApplication.ActivationPolicy { testActivationPolicy }
    // Without a real process, macOS takes all of them for the same app.
    override var hash: Int { Int(testProcessIdentifier) }
    override func isEqual(_ object: Any?) -> Bool {
        (object as? TestApplication)?.testProcessIdentifier == testProcessIdentifier
    }
}

/// Writes the part of an app that says who it is, which links it opens and what else belongs into its `Info.plist`.
func makeApplicationBundle(
    _ name: String,
    identifier: String,
    schemes: [String],
    info additions: [String: Any] = [:],
    in folder: URL
) throws -> URL {
    let bundle = folder.appendingPathComponent("\(name).app", isDirectory: true)
    let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    let info: [String: Any] = [
        "CFBundleIdentifier": identifier,
        "CFBundleName": name,
        "CFBundlePackageType": "APPL",
        "CFBundleURLTypes": [["CFBundleURLSchemes": schemes]]
    ]
    try PropertyListSerialization
        .data(fromPropertyList: info.merging(additions) { $1 }, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent("Info.plist"))
    return bundle
}

func display(_ id: String, name: String = "Display") -> DisplayInfo {
    DisplayInfo(id: id, name: name, frame: .zero)
}

func item(_ id: String, _ name: String) -> SwitcherItem {
    SwitcherItem(id: id, name: name, application: nil, launchURL: nil, iconPath: nil)
}

func known(_ id: String, _ name: String) -> SwitcherKnownApp {
    SwitcherKnownApp(id: id, name: name)
}

func itemNames(_ row: SwitcherCollectionRow) -> Set<String> {
    Set(row.items.map(\.name))
}

func makeRows(
    mode: SwitcherEverywhereAppsDisplayMode,
    collectionApps: [String: [SwitcherKnownApp]]? = nil,
    blockedIDs: Set<String> = [],
    runningItems: [SwitcherModelRunningItem]? = nil,
    equivalentStoredIDs: @escaping (String) -> Set<String> = { [$0] },
    identityQueryForStoredID: ((String) -> SwitcherIdentityQuery)? = nil
) -> [SwitcherCollectionRow] {
    makeModel(
        mode: mode,
        collectionApps: collectionApps,
        blockedIDs: blockedIDs,
        runningItems: runningItems,
        equivalentStoredIDs: equivalentStoredIDs,
        identityQueryForStoredID: identityQueryForStoredID
    ).rows
}

func makeModel(
    mode: SwitcherEverywhereAppsDisplayMode,
    collectionApps: [String: [SwitcherKnownApp]]? = nil,
    blockedIDs: Set<String> = [],
    runningItems: [SwitcherModelRunningItem]? = nil,
    equivalentStoredIDs: @escaping (String) -> Set<String> = { [$0] },
    identityQueryForStoredID: ((String) -> SwitcherIdentityQuery)? = nil
) -> SwitcherCollectionModel {
    let context = switcherBuilderContext()
    return SwitcherModelBuilder(
        configurations: context.configurations,
        collectionApps: collectionApps ?? context.collectionApps,
        blockedIDs: blockedIDs,
        includeBlocked: false,
        runningItems: runningItems ?? context.runningItems,
        everywhereMode: mode,
        quickAccessKey: "__every__",
        searchOnlyKey: "__search__",
        itemForStoredApp: { entry, runningItem in
            runningItem?.item ?? item(entry.id, entry.name)
        },
        sortItems: { lhs, rhs in
            lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        },
        identityQueryForStoredID: identityQueryForStoredID ?? { storedID in
            let identifiers = equivalentStoredIDs(storedID).union([storedID])
            return SwitcherIdentityQuery(
                directIdentifiers: identifiers,
                aliasIdentifiers: identifiers
            )
        }
    ).buildModel()
}

func switcherBuilderContext() -> (
    configurations: [DesktopConfiguration],
    collectionApps: [String: [SwitcherKnownApp]],
    runningItems: [SwitcherModelRunningItem]
) {
    let firstID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    let secondID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    let configurations = [
        DesktopConfiguration(id: firstID, name: "One", assignments: ["m1": 1]),
        DesktopConfiguration(id: secondID, name: "Two", assignments: ["m1": 2])
    ]
    return (
        configurations,
        [
            firstID.uuidString: [known("alpha", "Alpha")],
            secondID.uuidString: [known("beta", "Beta")],
            "__every__": [known("shared", "Shared")]
        ],
        [
            runningItem(id: "alpha", name: "Alpha", aliases: ["alias-alpha"]),
            runningItem(id: "beta", name: "Beta"),
            runningItem(id: "shared", name: "Shared")
        ]
    )
}

func runningItem(id: String, name: String, aliases: Set<String> = []) -> SwitcherModelRunningItem {
    SwitcherModelRunningItem(id: id, aliases: aliases.union([id]), item: item(id, name))
}

func layoutRow(itemCount: Int, name: String) -> SwitcherCollectionRow {
    let configurationID = UUID()
    let items = (0..<itemCount).map { index in
        item("app-\(index)", "App \(index + 1)")
    }
    return SwitcherCollectionRow(
        configurationIndex: 0,
        configuration: DesktopConfiguration(
            id: configurationID,
            name: name,
            assignments: ["m1": 1]
        ),
        items: items
    )
}
