import SwiftUI

/// Shows how the switcher looks right now, or with the option under the pointer.
struct SwitcherPreview: NSViewRepresentable {
    let renderer: SwitcherPreviewRenderer
    let variant: SwitcherPreviewRenderer.Variant?
    /// Grows whenever the switcher may look different.
    let revision: Int

    func makeNSView(context: Context) -> SwitcherPreviewView {
        SwitcherPreviewView(renderer: renderer)
    }

    func updateNSView(_ view: SwitcherPreviewView, context: Context) {
        view.show(variant, revision: revision)
    }
}

/// Holds the views of the switcher, drawn by the graphics card, so that nothing has to wait for a picture.
final class SwitcherPreviewView: NSView {
    private let renderer: SwitcherPreviewRenderer
    private var variant: SwitcherPreviewRenderer.Variant?
    private var revision = 0
    private var filledSize: NSSize?
    private var lastChange: TimeInterval = 0

    init(renderer: SwitcherPreviewRenderer) {
        self.renderer = renderer
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(renderer.overlayView)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Live preview of the switcher")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ variant: SwitcherPreviewRenderer.Variant?, revision: Int) {
        guard variant != self.variant || revision != self.revision else {
            return
        }
        self.variant = variant
        self.revision = revision
        if filledSize != nil {
            fadeUnlessChangesFollowQuickly()
        }
        filledSize = nil
        needsLayout = true
    }

    /// A slider that is being dragged should be followed at once.
    private func fadeUnlessChangesFollowQuickly() {
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastChange = now }
        guard now - lastChange > 0.2 else {
            return
        }
        let fade = CATransition()
        fade.duration = 0.15
        renderer.overlayView.layer?.add(fade, forKey: kCATransition)
    }

    /// The first layout can come before that, without knowing the screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard filledSize != bounds.size, let window, bounds.width > 0, bounds.height > 0 else {
            return
        }
        filledSize = bounds.size
        renderer.overlayView.frame = bounds
        renderer.show(variant, on: window.screen)
    }

    // The apps in the preview can neither be clicked nor read out one by one.

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func accessibilityChildren() -> [Any]? {
        []
    }
}
