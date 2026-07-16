import AppKit
import Foundation

final class SwitcherRenderer {
    var panel: SwitcherPanel?
    var stack: NSStackView?
    var titleOverlayView: SwitcherPassThroughOverlayView?
    var containerWidthConstraint: NSLayoutConstraint?
    var containerHeightConstraint: NSLayoutConstraint?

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
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.onScroll = onScroll

        let overlayView = SwitcherOverlayView()
        overlayView.wantsLayer = true
        overlayView.layer?.backgroundColor = NSColor.clear.cgColor
        overlayView.onCancel = onCancel
        overlayView.onScroll = onScroll
        overlayView.onMouseMoved = onMouseMoved
        panel.contentView = overlayView

        let effectView = NSVisualEffectView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 14
        effectView.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.distribution = .fill
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false
        effectView.addSubview(stack)

        let titleOverlayView = SwitcherPassThroughOverlayView()
        titleOverlayView.wantsLayer = true
        titleOverlayView.layer?.zPosition = 10_000
        titleOverlayView.translatesAutoresizingMaskIntoConstraints = false
        effectView.addSubview(titleOverlayView)

        overlayView.addSubview(effectView)
        overlayView.switcherContentView = effectView

        let widthConstraint = effectView.widthAnchor.constraint(equalToConstant: 560)
        let heightConstraint = effectView.heightAnchor.constraint(equalToConstant: 124)

        NSLayoutConstraint.activate([
            effectView.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
            effectView.centerYAnchor.constraint(equalTo: overlayView.centerYAnchor),
            widthConstraint,
            heightConstraint,
            stack.centerXAnchor.constraint(equalTo: effectView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: effectView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: effectView.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(greaterThanOrEqualTo: effectView.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: effectView.bottomAnchor, constant: -14),
            titleOverlayView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
            titleOverlayView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
            titleOverlayView.topAnchor.constraint(equalTo: effectView.topAnchor),
            titleOverlayView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor)
        ])

        self.panel = panel
        self.stack = stack
        self.titleOverlayView = titleOverlayView
        containerWidthConstraint = widthConstraint
        containerHeightConstraint = heightConstraint
    }
}
