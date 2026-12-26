import AppKit

/// Fills the real switcher with a large made-up setup: 9 collections with 10 apps each, 2 displays,
/// and 40 different apps, of which 30 have 3 windows each. The apps come with macOS, so names and
/// icons are real and the same on every Mac.
final class BenchmarkSetup {
    static let description = "9 collections, 40 apps, 90 windows, 2 displays"

    private let app = AppCoordinator()
    private let items: [SwitcherItem]
    private let collectionApps: [String: [SwitcherKnownApp]]
    private var snapshot: SwitcherPlacementSnapshot!
    /// Shown outside of every display, so nothing appears on the screen and no app loses the focus.
    private let window = NSWindow(
        contentRect: NSRect(x: -30_000, y: -30_000, width: 1_728, height: 1_080),
        styleMask: .borderless,
        backing: .buffered,
        defer: false
    )

    init() {
        let bundles = ["/System/Applications", "/System/Applications/Utilities"]
            .flatMap { folder in
                ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
                    .filter { $0.hasSuffix(".app") }
                    .sorted()
                    .map { URL(fileURLWithPath: "\(folder)/\($0)") }
            }
            .prefix(40)
        precondition(bundles.count == 40, "Expected 40 apps in /System/Applications")
        let items = bundles.enumerated().map { index, url in
            let name = url.deletingPathExtension().lastPathComponent
            return SwitcherItem(
                id: url.path,
                name: name,
                application: index < 30 ? DemoApplication(
                    processIdentifier: pid_t(90_000 + index),
                    bundleURL: url,
                    name: name
                ) : nil,
                launchURL: url,
                iconPath: url.path
            )
        }

        self.items = items

        let displays = ["display-1", "display-2"]
        let configurations = (0..<9).map { index in
            DesktopConfiguration(
                id: UUID(),
                name: "Collection \(index + 1)",
                assignments: ["display-1": index + 1, "display-2": index + 10]
            )
        }
        var collectionApps = [
            AppCoordinator.switcherQuickAccessKey: Self.entries(items.prefix(8)),
            AppCoordinator.switcherSearchOnlyKey: Self.entries(items.suffix(4))
        ]
        for (index, configuration) in configurations.enumerated() {
            collectionApps[configuration.id.uuidString] = (0..<10).map { offset in
                Self.entry(items[(index * 4 + offset) % items.count])
            }
        }
        self.collectionApps = collectionApps

        app.settings = AppSettings(selectedConfigurationID: configurations[1].id, configurations: configurations)
        app.settings.switcherEverywhereAppsDisplayMode = .separateTopRow
        app.settings.switcherWindowPerCollectionApps = Self.entries(items[4..<8])
        app.displays = displays.map { DisplayInfo(id: $0, name: $0, frame: window.frame) }
        for (index, display) in displays.enumerated() {
            app.managedDisplayIDByDisplayID[display] = display
            app.desktopSpaceIDByDisplayID[display] = Dictionary(
                uniqueKeysWithValues: (1...9).map { (index * 9 + $0, SpaceID(index * 9 + $0)) }
            )
        }

        let switcher = app.switcherCoordinator
        switcher.renderingController.visibleFrameOverride = NSRect(origin: .zero, size: window.frame.size)
        switcher.renderingController.buildSwitcherPanelIfNeeded()
        // The switcher believes that its own panel is hidden, which keeps it from taking the focus.
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = switcher.renderer.panel?.contentView
        window.orderBack(nil)
        for (index, item) in items.enumerated() {
            switcher.appUsageOrder[item.id] = TimeInterval(items.count - index)
        }
        snapshot = makeSnapshot()
        switcher.placementService.installKnownWindowsSnapshot(snapshot.knownWindowsByProcessID)
    }

    // The same steps as in SwitcherActivationController.showOrAdvanceWindowSwitcher, except for reading
    // the running apps from macOS.
    func open() {
        let switcher = app.switcherCoordinator
        switcher.selectedIndexByCollectionID.removeAll()
        switcher.searchController.resetSwitcherSearch()
        switcher.replaceCollectionModel(makeModel())
        switcher.unexpectedAppsController.apply(snapshot, refreshSelection: false)
        switcher.selectedCollectionIndex = switcher.renderingController.selectedConfigurationSwitcherRowIndex()
        switcher.selectedIndex = 0
        switcher.inputSelectionController.refreshSelectedSwitcherItems()
        switcher.renderingController.renderSwitcherItems()
        display()
    }

    func selectNextApp() {
        app.switcherCoordinator.inputSelectionController.selectSwitcherItem(offset: 1)
        display()
    }

    func selectNextCollection() {
        app.switcherCoordinator.inputSelectionController.selectSwitcherCollection(offset: 1)
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        display()
    }

    func type(_ letter: String) {
        app.switcherCoordinator.searchController.append(letter)
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        display()
    }

    func clearSearch() {
        app.switcherCoordinator.searchController.resetSwitcherSearch()
        app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        display()
    }

    /// Lets AppKit draw everything that changed and hands it to the window server.
    private func display() {
        window.layoutIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
    }

    private static func entry(_ item: SwitcherItem) -> SwitcherKnownApp {
        SwitcherKnownApp(id: item.id, name: item.name)
    }

    private static func entries(_ items: some Sequence<SwitcherItem>) -> [SwitcherKnownApp] {
        items.map(entry)
    }

    private func makeModel() -> SwitcherCollectionModel {
        let itemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let usage = app.switcherCoordinator.appUsageOrder
        return SwitcherModelBuilder(
            configurations: app.settings.configurations,
            collectionApps: collectionApps,
            blockedIDs: [],
            includeBlocked: false,
            runningItems: items.filter(\.isRunning).map {
                SwitcherModelRunningItem(id: $0.id, aliases: [$0.id, $0.name], item: $0)
            },
            everywhereMode: .separateTopRow,
            quickAccessKey: AppCoordinator.switcherQuickAccessKey,
            searchOnlyKey: AppCoordinator.switcherSearchOnlyKey,
            allDesktopsAppIDs: [],
            everywhereConfiguration: DesktopConfiguration(
                id: AppCoordinator.switcherEverywhereRowID,
                name: "Quick Access",
                assignments: [:]
            ),
            itemForStoredApp: { entry, runningItem in runningItem?.item ?? itemsByID[entry.id]! },
            sortItems: { lhs, rhs in usage[lhs.id] ?? 0 > usage[rhs.id] ?? 0 }
        ).buildModel()
    }

    /// Every app has windows on three desktops, so many are marked as unexpected.
    private func makeSnapshot() -> SwitcherPlacementSnapshot {
        var knownWindows: [pid_t: SwitcherKnownWindows] = [:]
        var spaces: [String: Set<SpaceID>] = [:]
        for (index, item) in items.enumerated() {
            guard let application = item.application else {
                continue
            }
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
