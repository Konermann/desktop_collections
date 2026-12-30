import AppKit
import Foundation

/// Owns the scenes and the views around them. The switcher has one with a panel, and its preview in the settings
/// another one.
final class SwitcherRenderer {
    static let panelCornerRadius: CGFloat = 14

    private(set) var panel: SwitcherPanel?
    private(set) var overlayView: SwitcherOverlayView?
    private(set) var effectView: NSVisualEffectView?
    /// The visible one.
    private(set) var scene: SwitcherScene?
    private var scenes: [SwitcherScene] = []

    /// The scene that shows a row already, or else one that nobody needs any more.
    ///
    /// - Parameter rowIDs: Each of these rows can have a scene of its own. Without them, all rows share one.
    func scene(for rowID: UUID?, keeping rowIDs: Set<UUID> = []) -> SwitcherScene? {
        guard let content = overlayView?.switcherContentView else {
            return nil
        }
        if let known = scenes.first(where: { $0.rowID == rowID }) {
            return known
        }
        if scenes.count < max(rowIDs.count, 1) {
            let scene = SwitcherScene()
            scene.isVisible = scenes.isEmpty
            scene.takesPointer = scenes.isEmpty
            content.addSubview(scene.view)
            scenes.append(scene)
        }
        let free = scenes.filter { !($0.rowID.map(rowIDs.contains) ?? false) }
        let scene = free.first { $0 !== self.scene } ?? free.first ?? scenes[0]
        scene.rowID = rowID
        return scene
    }

    /// The scene for a row if somebody has drawn it in advance.
    func readyScene(for rowID: UUID?) -> SwitcherScene? {
        scenes.first { $0.isReady && $0.rowID == rowID }
    }

    /// Frees all views that nobody sees.
    func releaseHiddenViews() {
        for hidden in scenes where hidden !== scene {
            hidden.view.removeFromSuperview()
        }
        scenes = scene.map { [$0] } ?? []
        scene?.releaseHiddenViews()
    }

    /// For changes of what the switcher shows.
    func forgetReadyScenes() {
        scenes.forEach { $0.isReady = false }
    }

    func show(_ scene: SwitcherScene) {
        if scene !== self.scene {
            self.scene?.isVisible = false
            scene.isVisible = true
            self.scene = scene
        }
    }

    /// Makes the panel as large as the visible scene.
    func fitOverlay() {
        if let scene, let overlayView {
            overlayView.panelSize = scene.size
            overlayView.layout()
        }
    }

    /// Draws what has changed and hands it to macOS at once, instead of after everything else that a key press does.
    func display() {
        let window = overlayView?.window
        window?.layoutIfNeeded()
        window?.displayIfNeeded()
        CATransaction.flush()
    }

    /// Only the visible apps react to the pointer.
    func updatePointerAreas() {
        for scene in scenes {
            scene.takesPointer = scene === self.scene
        }
    }

    func buildPanelIfNeeded(
        onScroll: @escaping (NSEvent) -> Void,
        onCancel: @escaping () -> Void,
        onMouseMoved: @escaping (NSEvent) -> Void
    ) {
        guard panel == nil else {
            return
        }

        let panel = SwitcherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.acceptsMouseMovedEvents = true
        // Above windows that always stay in front, and above the Dock.
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.onScroll = onScroll

        let effectView = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 560, height: 124))
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = Self.panelCornerRadius
        effectView.translatesAutoresizingMaskIntoConstraints = true

        let tintView = SwitcherBackdropTintView(frame: effectView.bounds)
        tintView.wantsLayer = true
        tintView.layer?.cornerRadius = Self.panelCornerRadius
        tintView.autoresizingMask = [.width, .height]
        effectView.addSubview(tintView)

        let overlayView = buildOverlay(around: effectView)
        overlayView.onCancel = onCancel
        overlayView.onScroll = onScroll
        overlayView.onMouseMoved = onMouseMoved
        panel.contentView = overlayView

        self.panel = panel
        self.effectView = effectView
    }

    /// Puts a view, which will contain the scenes, into the middle of another one.
    func buildOverlay(around contentView: NSView) -> SwitcherOverlayView {
        let overlayView = SwitcherOverlayView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        overlayView.wantsLayer = true
        overlayView.addSubview(contentView)
        overlayView.switcherContentView = contentView
        self.overlayView = overlayView
        return overlayView
    }
}
