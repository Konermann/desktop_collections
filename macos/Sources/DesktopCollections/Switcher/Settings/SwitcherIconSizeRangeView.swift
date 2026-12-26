import AppKit
import Foundation

final class SwitcherIconSizeRangeSlider: NSControl {
    enum Handle {
        case minimum
        case maximum
    }

    let purpose: SwitcherIconSizingPurpose
    var onValuesChanged: ((SwitcherIconSizeRange, Bool) -> Void)?
    private(set) var range: SwitcherIconSizeRange
    private var activeHandle: Handle = .minimum

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 620, height: 30) }

    init(purpose: SwitcherIconSizingPurpose, range: SwitcherIconSizeRange) {
        self.purpose = purpose
        self.range = range.normalized(for: purpose)
        super.init(frame: .zero)
        toolTip = "Adjust the minimum and maximum app icon sizes."
        setAccessibilityLabel(accessibilityName)
        updateAccessibilityValue()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setRange(_ range: SwitcherIconSizeRange) {
        self.range = range.normalized(for: purpose)
        updateAccessibilityValue()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let track = trackRect
        NSColor.separatorColor.withAlphaComponent(isEnabled ? 0.75 : 0.35).setFill()
        NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()

        let selectedTrack = NSRect(
            x: position(for: range.minimum),
            y: track.minY,
            width: max(0, position(for: range.maximum) - position(for: range.minimum)),
            height: track.height
        )
        NSColor.controlAccentColor.withAlphaComponent(isEnabled ? 0.90 : 0.35).setFill()
        NSBezierPath(roundedRect: selectedTrack, xRadius: 2, yRadius: 2).fill()

        let normalX = position(for: SwitcherIconSizeRange.normalScale)
        NSColor.secondaryLabelColor.withAlphaComponent(0.55).setStroke()
        let normalTick = NSBezierPath()
        normalTick.move(to: NSPoint(x: normalX, y: track.minY - 4))
        normalTick.line(to: NSPoint(x: normalX, y: track.maxY + 4))
        normalTick.lineWidth = 1
        normalTick.stroke()

        drawHandle(at: position(for: range.minimum), isActive: activeHandle == .minimum)
        drawHandle(at: position(for: range.maximum), isActive: activeHandle == .maximum)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, let window else {
            return
        }
        window.makeFirstResponder(self)
        let initialX = convert(event.locationInWindow, from: nil).x
        activeHandle = closestHandle(to: initialX)
        updateActiveHandle(at: initialX, isFinal: false)

        while let nextEvent = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let isFinal = nextEvent.type == .leftMouseUp
            updateActiveHandle(
                at: convert(nextEvent.locationInWindow, from: nil).x,
                isFinal: isFinal
            )
            if isFinal {
                break
            }
        }
    }

    override func keyDown(with event: NSEvent) {
        let direction: Double
        switch event.keyCode {
        case 123, 125: direction = -1
        case 124, 126: direction = 1
        default:
            super.keyDown(with: event)
            return
        }

        let delta = SwitcherIconSizeRange.step * direction
        let updated: SwitcherIconSizeRange
        switch activeHandle {
        case .minimum:
            updated = SwitcherIconSizeRange(
                minimum: range.minimum + delta,
                maximum: range.maximum
            ).normalized(for: purpose)
        case .maximum:
            updated = SwitcherIconSizeRange(
                minimum: range.minimum,
                maximum: range.maximum + delta
            ).normalized(for: purpose)
        }
        setRange(updated)
        onValuesChanged?(range, true)
    }

    private var accessibilityName: String {
        switch purpose {
        case .usage: "Icon sizes for rarely and often used apps"
        case .fitToSpace: "Smallest and largest icon size for the available space"
        }
    }

    private var trackRect: NSRect {
        NSRect(x: 9, y: bounds.midY - 2, width: max(1, bounds.width - 18), height: 4)
    }

    private func position(for value: Double) -> CGFloat {
        let fraction = (value - purpose.allowedMinimum) /
            (purpose.allowedMaximum - purpose.allowedMinimum)
        return trackRect.minX + CGFloat(fraction) * trackRect.width
    }

    private func value(at position: CGFloat) -> Double {
        let fraction = min(max((position - trackRect.minX) / trackRect.width, 0), 1)
        return purpose.allowedMinimum +
            Double(fraction) * (purpose.allowedMaximum - purpose.allowedMinimum)
    }

    private func closestHandle(to position: CGFloat) -> Handle {
        let minimumDistance = abs(position - self.position(for: range.minimum))
        let maximumDistance = abs(position - self.position(for: range.maximum))
        if minimumDistance == maximumDistance {
            return position <= self.position(for: SwitcherIconSizeRange.normalScale) ? .minimum : .maximum
        }
        return minimumDistance < maximumDistance ? .minimum : .maximum
    }

    private func updateActiveHandle(at position: CGFloat, isFinal: Bool) {
        let proposedValue = value(at: position)
        let updated: SwitcherIconSizeRange
        switch activeHandle {
        case .minimum:
            updated = SwitcherIconSizeRange(
                minimum: proposedValue,
                maximum: range.maximum
            ).normalized(for: purpose)
        case .maximum:
            updated = SwitcherIconSizeRange(
                minimum: range.minimum,
                maximum: proposedValue
            ).normalized(for: purpose)
        }
        setRange(updated)
        onValuesChanged?(range, isFinal)
    }

    private func drawHandle(at position: CGFloat, isActive: Bool) {
        let diameter: CGFloat = 16
        let rect = NSRect(
            x: position - diameter / 2,
            y: bounds.midY - diameter / 2,
            width: diameter,
            height: diameter
        )
        NSColor.controlBackgroundColor.setFill()
        let path = NSBezierPath(ovalIn: rect)
        path.fill()
        (isEnabled ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).setStroke()
        path.lineWidth = isActive ? 2 : 1
        path.stroke()
    }

    private func updateAccessibilityValue() {
        setAccessibilityValue(range.text)
    }
}

/// A switch with a range for each of the two ways to change the icon sizes, and a preview.
final class SwitcherIconSizingSettingsView: NSStackView {
    var onUsageRangeChanged: ((SwitcherIconSizeRange, Bool) -> Void)?
    var onFitToSpaceRangeChanged: ((SwitcherIconSizeRange, Bool) -> Void)?
    /// Tells the sizes on a display. The view asks again whenever they can have changed.
    var sizes: ((NSScreen?) -> SwitcherIconSizePreview)? {
        didSet { refreshPreview() }
    }

    private let preview = SwitcherIconSizePreviewView()
    private let fitToSpace: Section
    private let usage: Section

    init(
        fitToSpaceSwitch: NSView,
        fitToSpaceRange: SwitcherIconSizeRange,
        usageSwitch: NSView,
        usageRange: SwitcherIconSizeRange
    ) {
        fitToSpace = Section(switchRow: fitToSpaceSwitch, purpose: .fitToSpace, range: fitToSpaceRange)
        usage = Section(switchRow: usageSwitch, purpose: .usage, range: usageRange)
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 12
        // The preview grows with the icons, so it is below the controls that change it.
        [fitToSpace, usage, preview].forEach(addArrangedSubview)

        fitToSpace.slider.onValuesChanged = { [weak self] range, isFinal in
            self?.onFitToSpaceRangeChanged?(range, isFinal)
            self?.setFitToSpaceRange(range)
        }
        usage.slider.onValuesChanged = { [weak self] range, isFinal in
            self?.onUsageRangeChanged?(range, isFinal)
            self?.setUsageRange(range)
        }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setUsageRange(_ range: SwitcherIconSizeRange) {
        usage.show(range)
        refreshPreview()
    }

    func setFitToSpaceRange(_ range: SwitcherIconSizeRange) {
        fitToSpace.show(range)
        refreshPreview()
    }

    func setUsageControlsEnabled(_ isEnabled: Bool) {
        usage.setRangeEnabled(isEnabled)
        refreshPreview()
    }

    func setFitToSpaceControlsEnabled(_ isEnabled: Bool) {
        fitToSpace.setRangeEnabled(isEnabled)
        refreshPreview()
    }

    // The size also depends on the display and on the apps of the collection.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else {
            return
        }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didChangeScreenNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(refreshPreview), name: name, object: window
            )
        }
        refreshPreview()
    }

    @objc private func refreshPreview() {
        if let sizes {
            preview.show(sizes(window?.screen))
        }
    }

    private final class Section: NSStackView {
        let slider: SwitcherIconSizeRangeSlider
        private let value = copyableLabel("")

        init(switchRow: NSView, purpose: SwitcherIconSizingPurpose, range: SwitcherIconSizeRange) {
            slider = SwitcherIconSizeRangeSlider(purpose: purpose, range: range)
            super.init(frame: .zero)
            orientation = .vertical
            alignment = .leading
            spacing = 2
            value.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            value.textColor = .secondaryLabelColor
            let header = horizontalRow()
            [switchRow, NSView(), value].forEach(header.addArrangedSubview)
            header.widthAnchor.constraint(equalToConstant: SwitcherIconSizePreviewView.width).isActive = true
            slider.widthAnchor.constraint(equalToConstant: SwitcherIconSizePreviewView.width).isActive = true
            slider.heightAnchor.constraint(equalToConstant: 30).isActive = true
            addArrangedSubview(header)
            addArrangedSubview(slider)
            show(range)
        }

        required init(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func show(_ range: SwitcherIconSizeRange) {
            slider.setRange(range)
            value.stringValue = slider.range.text
        }

        func setRangeEnabled(_ isEnabled: Bool) {
            slider.isEnabled = isEnabled
            slider.alphaValue = isEnabled ? 1 : 0.50
            value.alphaValue = isEnabled ? 1 : 0.50
            slider.needsDisplay = true
        }
    }
}
