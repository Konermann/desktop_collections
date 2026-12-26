import AppKit

/// Draws the switcher into a picture, with its real code and the real apps, without opening it.
final class SwitcherPreviewRenderer {
    /// What the picture shows differently from the settings.
    enum Variant: Equatable {
        case option(SwitcherOption)
        case quickAccess(SwitcherEverywhereAppsDisplayMode)
    }

    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    /// - Returns: Nothing while the switcher itself is open, because both use the same views.
    func picture(of variant: Variant?, fitting area: NSSize, for view: NSView) -> NSImage? {
        withPreparedSwitcher(showing: variant, on: view.window?.screen) {
            let renderer = app.switcherCoordinator.renderer
            app.switcherCoordinator.renderingController.renderSwitcherItems()
            renderer.overlayView?.layoutSubtreeIfNeeded()
            guard let size = renderer.effectView?.bounds.size, size.width > 0, size.height > 0 else {
                return nil
            }
            let scale = min(area.width / size.width, area.height / size.height, 1)
            let picture = renderer.contentImage(
                scale: scale * (view.window?.backingScaleFactor ?? 2),
                appearance: view.effectiveAppearance
            )
            return picture.map {
                NSImage(cgImage: $0, size: NSSize(width: size.width * scale, height: size.height * scale))
            }
        }
    }

    /// Measures the switcher like a real opening, so the sizes are the real ones.
    func iconSizes(on screen: NSScreen?) -> SwitcherIconSizePreview? {
        withPreparedSwitcher(showing: nil, on: screen) {
            let switcher = app.switcherCoordinator
            let options = switcher.optionsController
            return SwitcherIconSizePreview(
                appearance: switcher.renderingController.switcherLayoutMetrics(for: screen).currentAppearance,
                usageRange: options.isAdaptiveSizingEnabled ? options.usageIconSizeRange : nil,
                place: options.shouldFitIconSizesToAvailableSpace ? currentPlace : nil
            )
        }
    }

    private var currentPlace: String? {
        app.switcherCoordinator.renderingController.selectedSwitcherRow().map { row in
            let apps = row.items.count == 1 ? "1 app" : "\(row.items.count) apps"
            return "\(row.configuration.name) with \(apps) on this display"
        }
    }

    /// Fills the hidden switcher and brings back everything afterwards.
    private func withPreparedSwitcher<Result>(
        showing variant: Variant?,
        on screen: NSScreen?,
        _ body: () -> Result?
    ) -> Result? {
        let switcher = app.switcherCoordinator
        let rendering = switcher.renderingController
        rendering.buildSwitcherPanelIfNeeded()
        guard switcher.renderer.panel?.isVisible != true else {
            return nil
        }

        let settings = app.settings
        let content = switcher.content
        let visibleFrame = rendering.visibleFrameOverride
        defer {
            app.settings = settings
            switcher.content = content
            rendering.visibleFrameOverride = visibleFrame
            switcher.renderer.clearRenderedState()
        }

        switch variant {
        case .option(let option): option.set(true, in: &app.settings)
        case .quickAccess(let mode): app.settings.switcherEverywhereAppsDisplayMode = mode
        case nil: break
        }
        rendering.visibleFrameOverride = visibleFrame ?? screen?.visibleFrame
        switcher.searchQuery = ""
        switcher.selectedIndexByCollectionID = [:]
        switcher.shouldDeferMissingPlacementStatus = !switcher.prepareRows()
        if variant == .option(.searchesAllCollections), let search = searchExample {
            switcher.searchQuery = search
            switcher.inputSelectionController.refreshSelectedSwitcherItems()
        }
        return body()
    }

    /// The first letters of an app that only another collection has.
    private var searchExample: String? {
        let switcher = app.switcherCoordinator
        guard let current = switcher.renderingController.selectedSwitcherRow() else {
            return nil
        }
        let ownKeys = Set((current.items + switcher.everywhereItems).map(\.dedupeKey))
        let otherItems = switcher.rows
            .filter { !$0.isEverywhereRow && $0.configuration.id != current.configuration.id }
            .flatMap(\.items)
        return otherItems.lazy
            .filter { !ownKeys.contains($0.dedupeKey) }
            .map { $0.name.prefix(while: \.isLetter).prefix(3).lowercased() }
            .first { $0.count > 1 }
    }
}

extension SwitcherRenderer {
    /// Draws everything inside the panel, also while the panel is hidden. The blurred background
    /// belongs to the window server and is missing.
    func contentImage(scale: CGFloat, appearance: NSAppearance) -> CGImage? {
        let layers: [NSView] = [connectionView, rowsCanvas, titleOverlayView].compactMap { $0 }
        guard let size = effectView?.bounds.size,
              let bitmap = NSBitmapImageRep(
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
            return nil
        }
        bitmap.size = size
        for layer in layers {
            // Vibrant text only looks right when the window server blends it with the backdrop.
            layer.appearance = appearance
            layer.cacheDisplay(in: layer.bounds, to: bitmap)
            layer.appearance = nil
        }
        return bitmap.cgImage
    }
}
