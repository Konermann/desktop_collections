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

final class SwitcherPreviewView: NSView {
    private let renderer: SwitcherPreviewRenderer
    private let picture = CALayer()
    private var variant: SwitcherPreviewRenderer.Variant?
    private var revision = 0
    private var drawnSize: NSSize?

    init(renderer: SwitcherPreviewRenderer) {
        self.renderer = renderer
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(picture)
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
        drawAgain()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        drawAgain()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        drawAgain()
    }

    private func drawAgain() {
        drawnSize = nil
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard drawnSize != bounds.size, window != nil, bounds.width > 0, bounds.height > 0 else {
            return
        }
        guard let image = renderer.picture(of: variant, fitting: bounds.size, for: self) else {
            return
        }
        // A new picture fades in, but it never moves.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.frame = NSRect(
            x: ((bounds.width - image.size.width) / 2).rounded(),
            y: ((bounds.height - image.size.height) / 2).rounded(),
            width: image.size.width,
            height: image.size.height
        )
        CATransaction.commit()
        if drawnSize == nil, picture.contents != nil {
            let fade = CATransition()
            fade.duration = 0.15
            picture.add(fade, forKey: "contents")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        CATransaction.commit()
        drawnSize = bounds.size
    }
}
