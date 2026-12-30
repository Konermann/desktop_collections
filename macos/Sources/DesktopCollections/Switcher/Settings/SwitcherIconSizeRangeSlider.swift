import AppKit
import SwiftUI

final class SwitcherIconSizeRangeSlider: NSControl {
    enum Handle {
        case minimum
        case maximum
    }

    let purpose: SwitcherIconSizingPurpose
    var onValuesChanged: ((SwitcherIconSizeRange, Bool) -> Void)?
    private(set) var range: SwitcherIconSizeRange
    /// The one that the arrow keys move. Tab goes to the other one.
    private var activeHandle: Handle = .minimum

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 30) }

    init(purpose: SwitcherIconSizingPurpose, range: SwitcherIconSizeRange) {
        self.purpose = purpose
        self.range = range.normalized(for: purpose)
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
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
        NSColor.quaternaryLabelColor.setFill()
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

        let hasFocus = window?.firstResponder === self
        drawHandle(at: position(for: range.minimum), isActive: hasFocus && activeHandle == .minimum)
        drawHandle(at: position(for: range.maximum), isActive: hasFocus && activeHandle == .maximum)
    }

    override func becomeFirstResponder() -> Bool {
        if let event = window?.currentEvent, event.type == .keyDown {
            activeHandle = event.modifierFlags.contains(.shift) ? .maximum : .minimum
        }
        needsDisplay = true
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        needsDisplay = true
        return super.resignFirstResponder()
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
        switch event.keyCode {
        case 123, 125: step(-1)
        case 124, 126: step(1)
        case 48 where activeHandle == (event.modifierFlags.contains(.shift) ? .maximum : .minimum):
            activeHandle = activeHandle == .minimum ? .maximum : .minimum
            needsDisplay = true
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityPerformIncrement() -> Bool {
        step(1)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        step(-1)
        return true
    }

    private func step(_ direction: Double) {
        guard isEnabled else {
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
        NSColor.white.setFill()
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

/// The slider for a page made with SwiftUI.
struct SwitcherIconSizeRangeControl: NSViewRepresentable {
    let purpose: SwitcherIconSizingPurpose
    let range: SwitcherIconSizeRange
    /// The second value is false while somebody still drags the slider.
    let change: (SwitcherIconSizeRange, Bool) -> Void

    func makeNSView(context: Context) -> SwitcherIconSizeRangeSlider {
        SwitcherIconSizeRangeSlider(purpose: purpose, range: range)
    }

    func updateNSView(_ slider: SwitcherIconSizeRangeSlider, context: Context) {
        slider.onValuesChanged = change
        slider.isEnabled = context.environment.isEnabled
        slider.setRange(range)
    }
}
