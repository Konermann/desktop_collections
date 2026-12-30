import AppKit

/// Fills the real switcher with a large made-up setup: 9 collections with 10 apps each, 2 displays,
/// and 40 different apps, of which 30 have 3 windows each. The apps come with macOS, so names and
/// icons are real and the same on every Mac.
final class BenchmarkSetup {
    static let description = "9 collections, 40 apps, 90 windows, 2 displays"

    private let app = AppCoordinator()
    private let apps: [URL]
    private let running: [DemoApplication]
    /// Shown outside of every display, so nothing appears on the screen and no app loses the focus.
    private let window = NSWindow(
        contentRect: NSRect(x: -30_000, y: -30_000, width: 1_728, height: 1_080),
        styleMask: .borderless,
        backing: .buffered,
        defer: false
    )

    private var switcher: SwitcherCoordinator {
        app.switcherCoordinator
    }

    init() {
        apps = Array(["/System/Applications", "/System/Applications/Utilities"]
            .flatMap { folder in
                ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
                    .filter { $0.hasSuffix(".app") }
                    .sorted()
                    .map { URL(fileURLWithPath: "\(folder)/\($0)") }
            }
            .prefix(40))
        precondition(apps.count == 40, "Expected 40 apps in /System/Applications")
        running = apps.prefix(30).enumerated().map { index, url in
            DemoApplication(processIdentifier: pid_t(90_000 + index), bundleURL: url, name: Self.name(of: url))
        }

        let displays = ["display-1", "display-2"]
        let configurations = (0..<9).map { index in
            DesktopConfiguration(
                id: UUID(),
                name: "Collection \(index + 1)",
                assignments: ["display-1": index + 1, "display-2": index + 10]
            )
        }
        app.settings = AppSettings(selectedConfigurationID: configurations[1].id, configurations: configurations)
        app.settings.switcherEverywhereAppsDisplayMode = .separateTopRow
        app.settings.switcherWindowPerCollectionApps = entries(4..<8)
        var collectionApps = [
            AppCoordinator.switcherQuickAccessKey: entries(0..<8),
            AppCoordinator.switcherSearchOnlyKey: entries(36..<40)
        ]
        for (index, configuration) in configurations.enumerated() {
            collectionApps[configuration.id.uuidString] = entries((index * 4)..<(index * 4 + 10))
        }
        app.settings.switcherCollectionApps = collectionApps
        app.displays = displays.map { DisplayInfo(id: $0, name: $0, frame: window.frame) }
        for (index, display) in displays.enumerated() {
            app.managedDisplayIDByDisplayID[display] = display
            app.desktopSpaceIDByDisplayID[display] = Dictionary(
                uniqueKeysWithValues: (1...9).map { (index * 9 + $0, SpaceID(index * 9 + $0)) }
            )
        }

        switcher.discoveryController.runningApplications.runningApplications = { [running] in running }
        switcher.renderingController.visibleFrameOverride = NSRect(origin: .zero, size: window.frame.size)
        switcher.renderingController.buildSwitcherPanelIfNeeded()
        // The switcher believes that its own panel is hidden, which keeps it from taking the focus.
        window.appearance = NSAppearance(named: .darkAqua)
        // An animation outside of every display never ends, and would block a thread each time.
        window.animationBehavior = .none
        window.contentView = switcher.renderer.panel?.contentView
        window.orderBack(nil)
        for (index, url) in apps.enumerated() {
            switcher.appUsageOrder[url.path] = TimeInterval(apps.count - index)
        }
        switcher.placementSnapshotController.cachedSnapshot = makeSnapshot()
    }

    // The steps between a key press and the finished picture, as in SwitcherActivationController and
    // SwitcherInputSelectionController, but without the focus. "prepare" is what the app does while nobody waits.

    func close() {
        window.orderOut(nil)
        CATransaction.flush()
    }

    func prepareOpening() {
        close()
        switcher.preparation.drawOpening()
    }

    func open() {
        precondition(switcher.preparation.useOpening(), "the switcher should be drawn already")
        window.orderFrontRegardless()
        switcher.renderer.display()
    }

    /// Something has changed a moment ago, so there is nothing to show yet.
    func openUnprepared() {
        switcher.prepareRows()
        switcher.renderingController.renderSwitcherItems()
        window.orderFrontRegardless()
        switcher.renderer.display()
    }

    func selectNextApp() {
        switcher.inputSelectionController.selectSwitcherItem(offset: 1)
        switcher.renderer.display()
    }

    func prepareNextCollection() {
        switcher.renderingController.renderSwitcherItems()
        for index in switcher.inputSelectionController.rowsWithinOneKey where index != switcher.selectedCollectionIndex {
            switcher.preparation.drawNeighbor(index)
        }
        switcher.renderer.display()
    }

    func selectNextCollection() {
        switcher.inputSelectionController.selectSwitcherCollection(offset: 1)
        precondition(switcher.preparation.showNeighbor(), "the next collection should be drawn already")
    }

    func type(_ letter: String) {
        switcher.searchController.append(letter)
        switcher.renderingController.renderSwitcherItems()
        switcher.renderer.display()
    }

    func clearSearch() {
        switcher.searchController.resetSwitcherSearch()
        switcher.inputSelectionController.refreshSelectedSwitcherItems()
        switcher.renderingController.renderSwitcherItems()
        switcher.renderer.display()
    }

    private static func name(of url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }

    private func entries(_ range: Range<Int>) -> [SwitcherKnownApp] {
        range.map { apps[$0 % apps.count] }.map { SwitcherKnownApp(id: $0.path, name: Self.name(of: $0)) }
    }

    /// Every app has windows on three desktops, so many are marked as unexpected.
    private func makeSnapshot() -> SwitcherPlacementSnapshot {
        let items = switcher.discoveryController.availableSwitcherCollectionModel().allItems
        var knownWindows: [pid_t: SwitcherKnownWindows] = [:]
        var spaces: [String: Set<SpaceID>] = [:]
        for (index, application) in running.enumerated() {
            var spaceByWindow: [WindowID: Set<SpaceID>] = [:]
            var allSpaces: Set<SpaceID> = []
            for window in 0..<3 {
                let space = SpaceID((index * 5 + window * 7) % 18 + 1)
                spaceByWindow[WindowID(1_000 + index * 10 + window)] = [space]
                allSpaces.insert(space)
            }
            knownWindows[application.processIdentifier] = SwitcherKnownWindows(
                ids: Set(spaceByWindow.keys),
                spaceIDs: allSpaces,
                spaceIDsByWindowID: spaceByWindow,
                isComplete: true
            )
            guard let item = items.first(where: { $0.application === application }) else {
                preconditionFailure("\(apps[index].path) should be in the switcher")
            }
            spaces[item.dedupeKey] = allSpaces
        }
        var targets: [UUID: Set<SpaceID>] = [:]
        for configuration in app.settings.configurations {
            targets[configuration.id] = Set(configuration.assignments.values.map { SpaceID($0) })
        }
        return SwitcherPlacementSnapshot(
            id: UUID(),
            capturedAt: Date(),
            knownWindowsByProcessID: knownWindows,
            spaceIDsByItemKey: spaces,
            openWindowSpaceIDsByItemKey: spaces,
            openWindowItemKeys: Set(spaces.keys),
            targetSpaceIDsByConfigurationID: targets
        )
    }
}
