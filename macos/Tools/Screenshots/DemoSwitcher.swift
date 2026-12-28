import AppKit

/// Runs the real switcher model, placement and rendering code on the demo story.
final class DemoSwitcher {
    private let app: AppCoordinator
    private let itemsByName: [String: SwitcherItem]

    init(visibleFrame: NSRect) throws {
        try Self.writeUsageCounts(identifiedBy: \.name)
        app = AppCoordinator()
        var items: [String: SwitcherItem] = [:]
        for (index, demoApp) in DemoStory.apps.enumerated() {
            let url = DemoStory.bundleURL(for: demoApp)
            items[demoApp.name] = SwitcherItem(
                id: demoApp.name,
                name: demoApp.name,
                application: demoApp.windows.isEmpty ? nil : DemoPlacement.application(at: index),
                launchURL: url,
                iconPath: url.path
            )
        }
        itemsByName = items

        app.settings = Self.makeSettings()
        app.displays = DemoStory.Display.allCases.map {
            DisplayInfo(id: $0.rawValue, name: $0.title, frame: visibleFrame)
        }
        DemoPlacement.addDesktops(to: app)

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
        let snapshot = DemoPlacement.snapshot(of: Array(items.values))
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
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(panelSize.width * scale),
            pixelsHigh: Int(panelSize.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fatalError("The switcher panel was not built.")
        }
        bitmap.size = panelSize
        layers.forEach { Self.sharpenTexts(in: $0, pixelsPerPoint: scale) }
        for layer in layers {
            // Vibrant text only looks right when the window server blends it with the backdrop.
            layer.appearance = NSAppearance(named: .darkAqua)
            layer.cacheDisplay(in: layer.bounds, to: bitmap)
            layer.appearance = nil
        }
        return bitmap.cgImage!
    }

    /// The names are pictures that only have as many pixels as the display needs.
    private static func sharpenTexts(in view: NSView, pixelsPerPoint: CGFloat) {
        (view as? SwitcherText)?.content.pixelsPerPoint = pixelsPerPoint
        view.subviews.forEach { sharpenTexts(in: $0, pixelsPerPoint: pixelsPerPoint) }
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
            configurations: DemoStory.Collection.allCases.map(\.configuration)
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
            if demoApp.isOnlyInSearch {
                collectionApps[AppCoordinator.switcherSearchOnlyKey, default: []].append(entry)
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
            itemForStoredApp: { [itemsByName] entry, _ in itemsByName[entry.id]! },
            sortItems: { lhs, rhs in Self.order(of: lhs) < Self.order(of: rhs) }
        ).buildModel()
    }

    private static func order(of item: SwitcherItem) -> Int {
        DemoStory.apps.firstIndex { $0.name == item.name } ?? .max
    }

    /// Usage statistics decide the icon sizes, so the demo needs a file with invented counts.
    static func writeUsageCounts(identifiedBy identifier: (DemoStory.App) -> String) throws {
        var archive = UsageStatisticsArchive()
        for demoApp in DemoStory.apps {
            guard let fingerprint = UsageAppKey.fingerprint(for: identifier(demoApp)) else {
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
