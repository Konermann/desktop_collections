import AppKit

/// Runs the real switcher model, placement and rendering code on the demo story.
final class DemoSwitcher {
    private let app: AppCoordinator
    private let itemsByName: [String: SwitcherItem]

    init(visibleFrame: NSRect) throws {
        try Self.writeUsageCounts()
        app = AppCoordinator()
        var items: [String: SwitcherItem] = [:]
        for (index, demoApp) in DemoStory.apps.enumerated() {
            let url = DemoStory.bundleURL(for: demoApp)
            items[demoApp.name] = SwitcherItem(
                id: demoApp.name,
                name: demoApp.name,
                application: demoApp.windows.isEmpty ? nil : DemoApplication(
                    processIdentifier: pid_t(90_000 + index),
                    bundleURL: url,
                    name: demoApp.name
                ),
                launchURL: url,
                iconPath: url.path
            )
        }
        itemsByName = items

        app.settings = Self.makeSettings()
        app.displays = DemoStory.Display.allCases.map {
            DisplayInfo(id: $0.rawValue, name: $0.title, frame: visibleFrame)
        }
        for display in DemoStory.Display.allCases {
            app.managedDisplayIDByDisplayID[display.rawValue] = display.rawValue
            app.desktopSpaceIDByDisplayID[display.rawValue] = Dictionary(
                uniqueKeysWithValues: DemoStory.Collection.allCases.map {
                    (display == .laptop ? $0.laptopDesktop : $0.monitorDesktop, display.spaceID(for: $0))
                }
            )
        }

        let switcher = app.switcherCoordinator
        switcher.renderingController.visibleFrameOverride = visibleFrame
        switcher.renderingController.buildSwitcherPanelIfNeeded()
        switcher.renderer.panel?.setFrame(visibleFrame, display: false)
        switcher.renderer.panel?.appearance = NSAppearance(named: .darkAqua)
        switcher.replaceCollectionModel(makeModel())
        // The switcher sorts by last use and identifies running apps by their bundle path.
        for (index, demoApp) in DemoStory.apps.enumerated() {
            let lastUse = TimeInterval(DemoStory.apps.count - index)
            switcher.appUsageOrder[demoApp.name] = lastUse
            switcher.appUsageOrder[DemoStory.bundleURL(for: demoApp).path] = lastUse
        }
        let snapshot = makeSnapshot()
        switcher.placementService.installKnownWindowsSnapshot(snapshot.knownWindowsByProcessID)
        switcher.unexpectedAppsController.apply(snapshot, refreshSelection: false)
    }

    // MARK: - Input

    /// Without a collection, this goes from the current one to Quick Access.
    func select(_ collection: DemoStory.Collection?, app name: String? = nil, search: String = "") {
        let switcher = app.switcherCoordinator
        if let index = rowIndex(of: collection) {
            if collection == nil {
                switcher.returnCollectionIndexBeforeEverywhere = switcher.selectedCollectionIndex
            }
            switcher.selectedCollectionIndex = index
        }
        switcher.searchQuery = search
        switcher.selectedIndex = 0
        switcher.inputSelectionController.refreshSelectedSwitcherItems()
        if let name, let index = switcher.items.firstIndex(where: { $0.name == name }) {
            switcher.selectedIndex = index
        }
        switcher.renderingController.renderSwitcherItems()
        switcher.renderer.overlayView?.layoutSubtreeIfNeeded()
    }

    // MARK: - Output

    var panelSize: NSSize {
        app.switcherCoordinator.renderer.effectView?.bounds.size ?? .zero
    }

    /// Draws everything inside the panel. The blurred background belongs to the window server and
    /// is added by the scene.
    func contentImage(scale: CGFloat) -> CGImage {
        let renderer = app.switcherCoordinator.renderer
        let layers: [NSView] = [renderer.connectionView, renderer.rowsCanvas, renderer.titleOverlayView].compactMap { $0 }
        guard layers.count == 3 else {
            fatalError("The switcher panel was not built.")
        }
        let size = panelSize
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * scale),
            pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fatalError("Could not create a \(size) bitmap.")
        }
        bitmap.size = size
        for layer in layers {
            // Vibrant text only looks right when the window server blends it with the backdrop.
            layer.appearance = NSAppearance(named: .darkAqua)
            layer.cacheDisplay(in: layer.bounds, to: bitmap)
        }
        return bitmap.cgImage!
    }

    /// Frame of a tile inside the panel, with the origin at the top left.
    func tileFrame(app name: String, in collection: DemoStory.Collection?) -> NSRect? {
        let switcher = app.switcherCoordinator
        guard let rowIndex = rowIndex(of: collection), let canvas = switcher.renderer.rowsCanvas else {
            return nil
        }
        let items = rowIndex == switcher.selectedCollectionIndex ? switcher.items : switcher.rows[rowIndex].items
        guard let itemIndex = items.firstIndex(where: { $0.name == name }),
              let tile = switcher.renderer.renderedIconViewsByRowIndex[rowIndex]?[itemIndex] else {
            return nil
        }
        return tile.convert(tile.bounds, to: canvas)
    }

    /// Quick Access is the row without a collection.
    private func rowIndex(of collection: DemoStory.Collection?) -> Int? {
        app.switcherCoordinator.rows.firstIndex { row in
            collection.map { row.configuration.id == $0.id } ?? row.isEverywhereRow
        }
    }

    // MARK: - Demo data

    private static func makeSettings() -> AppSettings {
        var settings = AppSettings(
            selectedConfigurationID: DemoStory.Collection.work.id,
            configurations: DemoStory.Collection.allCases.map {
                DesktopConfiguration(id: $0.id, name: $0.title, assignments: [
                    DemoStory.Display.laptop.rawValue: $0.laptopDesktop,
                    DemoStory.Display.monitor.rawValue: $0.monitorDesktop
                ])
            }
        )
        settings.switcherEverywhereAppsDisplayMode = .separateTopRow
        settings.switcherWindowPerCollectionApps = DemoStory.apps
            .filter(\.opensWindowPerCollection)
            .map { SwitcherKnownApp(id: $0.name, name: $0.name) }
        settings.switcherFitToSpaceIconSizeRange = SwitcherIconSizeRange(minimum: 1, maximum: 1.4)
        return settings
    }

    private func makeModel() -> SwitcherCollectionModel {
        var collectionApps: [String: [SwitcherKnownApp]] = [:]
        for demoApp in DemoStory.apps {
            let entry = SwitcherKnownApp(id: demoApp.name, name: demoApp.name)
            for collection in demoApp.collections {
                collectionApps[collection.id.uuidString, default: []].append(entry)
            }
            if demoApp.isQuickAccess {
                collectionApps[AppCoordinator.switcherQuickAccessKey, default: []].append(entry)
            }
        }
        return SwitcherModelBuilder(
            configurations: app.settings.configurations,
            collectionApps: collectionApps,
            blockedIDs: [],
            includeBlocked: false,
            runningItems: itemsByName.values.filter(\.isRunning).map {
                SwitcherModelRunningItem(id: $0.id, aliases: [$0.id], item: $0)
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
            itemForStoredApp: { [itemsByName] entry, _ in itemsByName[entry.id]! },
            sortItems: { lhs, rhs in Self.order(of: lhs) < Self.order(of: rhs) }
        ).buildModel()
    }

    private func makeSnapshot() -> SwitcherPlacementSnapshot {
        var knownWindows: [pid_t: SwitcherKnownWindows] = [:]
        var spaceIDs: [String: Set<SpaceID>] = [:]
        for (index, demoApp) in DemoStory.apps.enumerated() {
            guard let item = itemsByName[demoApp.name], let application = item.application else {
                continue
            }
            var spacesByWindow: [WindowID: Set<SpaceID>] = [:]
            for (offset, window) in demoApp.windows.enumerated() {
                spacesByWindow[WindowID(1_000 + index * 10 + offset)] = [
                    window.display.spaceID(for: window.collection)
                ]
            }
            let allSpaces = Set(spacesByWindow.values.flatMap { $0 })
            knownWindows[application.processIdentifier] = SwitcherKnownWindows(
                ids: Set(spacesByWindow.keys),
                spaceIDs: allSpaces,
                spaceIDsByWindowID: spacesByWindow,
                isComplete: true
            )
            spaceIDs[item.dedupeKey] = allSpaces
        }
        return SwitcherPlacementSnapshot(
            id: UUID(),
            capturedAt: Date(),
            knownWindowsByProcessID: knownWindows,
            spaceIDsByItemKey: spaceIDs,
            openWindowSpaceIDsByItemKey: spaceIDs,
            openWindowItemKeys: Set(spaceIDs.keys),
            targetSpaceIDsByConfigurationID: Dictionary(
                uniqueKeysWithValues: DemoStory.Collection.allCases.map { collection in
                    (collection.id, Set(DemoStory.Display.allCases.map { $0.spaceID(for: collection) }))
                }
            )
        )
    }

    private static func order(of item: SwitcherItem) -> Int {
        DemoStory.apps.firstIndex { $0.name == item.name } ?? .max
    }

    /// Usage statistics decide the icon sizes, so the demo needs a file with invented counts.
    private static func writeUsageCounts() throws {
        var archive = UsageStatisticsArchive()
        for demoApp in DemoStory.apps {
            guard let fingerprint = UsageAppKey.fingerprint(for: demoApp.name) else {
                continue
            }
            for _ in 0..<demoApp.uses {
                archive.record(fingerprint: fingerprint, displayName: demoApp.name, at: Date())
            }
        }
        try UsageStatisticsStore(url: AppPaths.support.appendingPathComponent("usage-statistics.json"))
            .save(archive)
    }
}
