import AppKit
import SwiftUI

/// The settings window on the wallpaper of the other pictures. The pages are the real ones, filled with the
/// invented setup. The title and the list of pages are drawn here, because the window server adds them to
/// a real window together with their glass.
final class SettingsScene {
    private static let size = SettingsWindowMetrics.preferredContentSize
    private static let radius: CGFloat = 26

    private let app = AppCoordinator()

    /// All shortcuts for desktops are on, whatever this Mac has.
    private struct DesktopKeys: SystemShortcutStore {
        func shortcut(_ id: Int) -> SystemShortcut? {
            DesktopShortcuts.standard(for: id - 117)
        }

        func turnOn(_: [Int: SystemShortcut]) {}
    }

    init() throws {
        DesktopShortcuts.store = DesktopKeys()
        app.missingSetup.hasAccess = { true }
        BubbleCanvas.drawsPictures = true
        try DemoSwitcher.writeUsageCounts(identifiedBy: { DemoStory.bundleURL(for: $0).path })
        app.settings = Self.makeSettings()
        app.displays = [
            DisplayInfo(
                id: DemoStory.Display.laptop.rawValue,
                name: DemoStory.Display.laptop.title,
                frame: NSRect(origin: .zero, size: Screenshots.screen),
                isBuiltIn: true
            ),
            DisplayInfo(
                id: DemoStory.Display.monitor.rawValue,
                name: DemoStory.Display.monitor.title,
                frame: NSRect(x: Screenshots.screen.width, y: 120, width: 2560, height: 1440)
            )
        ]
        let switcher = app.switcherCoordinator
        switcher.renderingController.visibleFrameOverride = DesktopScene.visibleFrame(for: Screenshots.screen)
        switcher.appIdentityCacheController.applicationFolders = []
        for (index, demoApp) in DemoStory.apps.enumerated() {
            switcher.appUsageOrder[DemoStory.bundleURL(for: demoApp).path] = TimeInterval(DemoStory.apps.count - index)
        }
        let running = DemoStory.apps.indices
            .filter { !DemoStory.apps[$0].windows.isEmpty }
            .map(DemoPlacement.application)
        switcher.discoveryController.runningApplications.runningApplications = { running }
        DemoPlacement.addDesktops(to: app)
        let model = switcher.discoveryController.availableSwitcherCollectionModel()
        switcher.placementSnapshotController.cachedSnapshot = DemoPlacement.snapshot(of: model.allItems)

        app.linkRoutingController = LinkRoutingController(app: app, registry: Self.linkTypes)
        app.codeLinkRoutingController = CodeLinkRoutingController(
            app: app,
            applicationResolver: app.routedApplicationResolver,
            deliveryService: app.applicationLinkDeliveryService,
            registry: Self.linkTypes
        )
        // Switches have their color only in the active window of the active app.
        let isTrue = imp_implementationWithBlock({ _ in true } as @convention(block) (NSObject) -> Bool)
        if let isActive = class_getInstanceMethod(NSWindow.self, NSSelectorFromString("hasKeyAppearance")) {
            method_setImplementation(isActive, isTrue)
        }
        app.settingsWindowCoordinator.buildWindow()
        app.window.appearance = NSAppearance(named: .aqua)
        app.window.setContentSize(Self.size)
    }

    /// - Parameter prepare: Changes the page once it is open.
    func image(of tab: SettingsTab, height: CGFloat = SettingsScene.size.height, prepare: (AppCoordinator) -> Void = { _ in }) -> CGImage {
        let size = NSSize(width: Self.size.width, height: height)
        app.window.setContentSize(size)
        app.settingsWindowModel.selectTab(tab)
        app.settingsWindowCoordinator.refreshSelectedPage()
        Self.settle(app.window.contentView!)
        prepare(app)
        let page = Self.picture(of: app.window.contentView!)
        let listWidth = SettingsWindowMetrics.sidebarWidth + 16
        let list = MainActor.assumeIsolated {
            let content = PageList(selected: tab).frame(width: listWidth, height: size.height)
            let renderer = ImageRenderer(content: content.environment(\.colorScheme, .light))
            renderer.scale = 2
            return renderer.cgImage!
        }

        let canvas = SceneCanvas(size: NSSize(width: size.width + 100, height: size.height + 100), scale: 2)
        let wallpaper = DesktopScene(display: .laptop, collection: .work, size: canvas.size).wallpaper(scale: 1)
        let frame = canvas.bounds.insetBy(dx: 50, dy: 50)
        canvas.draw {
            draw(wallpaper, in: canvas.bounds)
            drawShadow(under: frame, radius: Self.radius, blur: 34, offset: 14, alpha: 0.4)
            withClip(frame, radius: Self.radius) {
                fill(frame, .white)
                draw(page, in: frame)
                let listFrame = NSRect(x: frame.minX, y: frame.minY, width: listWidth, height: frame.height)
                fill(listFrame, .white)
                draw(list, in: listFrame)
                text(tab.title, at: NSPoint(x: listFrame.maxX + 24, y: frame.minY + 22), size: 15, weight: .semibold, color: .black)
            }
        }
        return canvas.image
    }

    /// Pages update a moment after something has changed.
    private static func settle(_ view: NSView) {
        for _ in 0..<4 {
            view.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
    }

    private static func picture(of view: NSView) -> CGImage {
        settle(view)
        let picture = SceneCanvas(size: view.bounds.size, scale: 2)
        let bitmap = NSBitmapImageRep(cgImage: picture.image)
        bitmap.size = view.bounds.size
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: bitmap)
        }
        return bitmap.cgImage!
    }

    // MARK: - Demo data

    private static func makeSettings() -> AppSettings {
        var settings = AppSettings(
            selectedConfigurationID: DemoStory.Collection.work.id,
            configurations: DemoStory.Collection.allCases.map(\.configuration)
        )
        func entry(_ demoApp: DemoStory.App) -> SwitcherKnownApp {
            SwitcherKnownApp(id: DemoStory.bundleURL(for: demoApp).path, name: demoApp.name)
        }
        var places: [String: [SwitcherKnownApp]] = [
            AppCoordinator.switcherQuickAccessKey: DemoStory.apps.filter(\.isQuickAccess).map(entry),
            AppCoordinator.switcherSearchOnlyKey: DemoStory.apps.filter(\.isOnlyInSearch).map(entry)
        ]
        for collection in DemoStory.Collection.allCases {
            places[collection.id.uuidString] = DemoStory.apps.filter { $0.collections.contains(collection) }.map(entry)
        }
        settings.switcherCollectionApps = places
        settings.switcherWindowPerCollectionApps = DemoStory.apps.filter(\.opensWindowPerCollection).map(entry)
        settings.switcherAppDisplayNames = Dictionary(
            DemoStory.apps.map { (DemoStory.bundleURL(for: $0).path, $0.name) },
            uniquingKeysWith: { first, _ in first }
        )
        settings.switcherEverywhereAppsDisplayMode = .separateTopRow
        return settings
    }

    /// Links are on, but nothing asks or changes the real Mac. The Finder stands in for this app, which is no
    /// bundle here.
    private static let linkTypes = LinkTypeRegistry(
        ownApplication: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
        defaultApplication: { _ in URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app") },
        applications: { scheme in
            let names = scheme.hasPrefix("http") ? ["Google Chrome", "Firefox", "Safari"] : ["VS Code"]
            return DemoStory.apps.filter { names.contains($0.name) }.map(DemoStory.bundleURL)
        },
        register: { _ in },
        setDefaultApplication: { _, _, _ in }
    )
}

private struct PageList: View {
    let selected: SettingsTab

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                ForEach([0xff5f57, 0xfebc2e, 0x28c840] as [UInt32], id: \.self) { color in
                    Circle().fill(Color(nsColor: NSColor(hex: color))).frame(width: 14, height: 14)
                }
            }
            .padding(.leading, 14)
            .frame(height: 58)
            ForEach(SettingsTabGroup.allCases, id: \.self) { group in
                if let title = group.title {
                    Text(title)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(EdgeInsets(top: 14, leading: 14, bottom: 4, trailing: 0))
                }
                ForEach(group.tabs, id: \.self, content: row)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.95), in: RoundedRectangle(cornerRadius: 18))
        .padding([.leading, .top, .bottom], 8)
    }

    private func row(_ tab: SettingsTab) -> some View {
        HStack(spacing: 8) {
            Image(systemName: tab.symbolName)
                .foregroundStyle(Color.accentColor)
                .frame(width: 22)
            Text(tab.title)
            Spacer()
        }
        .padding(.leading, 8)
        .frame(height: 32)
        .background(Color.primary.opacity(tab == selected ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 10)
    }
}
