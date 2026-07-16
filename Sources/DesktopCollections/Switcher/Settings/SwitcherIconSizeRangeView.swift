import AppKit
import Foundation

final class SwitcherIconSizeRangeSlider: NSControl {
    enum Handle {
        case minimum
        case maximum
    }

    var onValuesChanged: ((SwitcherIconSizeRange, Bool) -> Void)?
    private(set) var range = SwitcherIconSizeRange.defaultValue
    private var activeHandle: Handle = .minimum

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 420, height: 30) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        toolTip = "Adjust the minimum and maximum usage-based app icon sizes."
        setAccessibilityLabel("Usage-based app icon size range")
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    func setRange(_ range: SwitcherIconSizeRange) {
        self.range = range.normalized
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
            ).normalized
        case .maximum:
            updated = SwitcherIconSizeRange(
                minimum: range.minimum,
                maximum: range.maximum + delta
            ).normalized
        }
        setRange(updated)
        onValuesChanged?(range, true)
    }

    private var trackRect: NSRect {
        NSRect(x: 9, y: bounds.midY - 2, width: max(1, bounds.width - 18), height: 4)
    }

    private func position(for value: Double) -> CGFloat {
        let fraction = (value - SwitcherIconSizeRange.allowedMinimum) /
            (SwitcherIconSizeRange.allowedMaximum - SwitcherIconSizeRange.allowedMinimum)
        return trackRect.minX + CGFloat(fraction) * trackRect.width
    }

    private func value(at position: CGFloat) -> Double {
        let fraction = min(max((position - trackRect.minX) / trackRect.width, 0), 1)
        return SwitcherIconSizeRange.allowedMinimum +
            Double(fraction) * (SwitcherIconSizeRange.allowedMaximum - SwitcherIconSizeRange.allowedMinimum)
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
            updated = SwitcherIconSizeRange(minimum: proposedValue, maximum: range.maximum).normalized
        case .maximum:
            updated = SwitcherIconSizeRange(minimum: range.minimum, maximum: proposedValue).normalized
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
        setAccessibilityValue(String(format: "%.2fx to %.2fx", range.minimum, range.maximum))
    }
}

final class SwitcherIconSizeRangeView: NSStackView {
    var onRangeChanged: ((SwitcherIconSizeRange, Bool) -> Void)?
    private let rangeSlider = SwitcherIconSizeRangeSlider(frame: .zero)
    private let minimumLabel = copyableLabel("")
    private let maximumLabel = copyableLabel("")
    private let minimumIcon = NSImageView()
    private let maximumIcon = NSImageView()
    private var minimumWidthConstraint: NSLayoutConstraint!
    private var minimumHeightConstraint: NSLayoutConstraint!
    private var maximumWidthConstraint: NSLayoutConstraint!
    private var maximumHeightConstraint: NSLayoutConstraint!

    init(range: SwitcherIconSizeRange) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 8

        let demoIcon = NSApp.applicationIconImage ?? DesktopCollectionsAppIcon.make()
        minimumIcon.image = demoIcon
        maximumIcon.image = demoIcon
        let normalIcon = NSImageView(image: demoIcon)
        [minimumIcon, normalIcon, maximumIcon].forEach {
            $0.imageScaling = .scaleProportionallyUpOrDown
        }

        minimumWidthConstraint = minimumIcon.widthAnchor.constraint(equalToConstant: 44)
        minimumHeightConstraint = minimumIcon.heightAnchor.constraint(equalToConstant: 44)
        maximumWidthConstraint = maximumIcon.widthAnchor.constraint(equalToConstant: 44)
        maximumHeightConstraint = maximumIcon.heightAnchor.constraint(equalToConstant: 44)
        NSLayoutConstraint.activate([
            minimumWidthConstraint,
            minimumHeightConstraint,
            maximumWidthConstraint,
            maximumHeightConstraint,
            normalIcon.widthAnchor.constraint(equalToConstant: 44),
            normalIcon.heightAnchor.constraint(equalToConstant: 44)
        ])

        let previews = NSStackView(views: [
            preview(icon: minimumIcon, label: minimumLabel),
            preview(icon: normalIcon, label: copyableLabel("Normal 1.00x")),
            preview(icon: maximumIcon, label: maximumLabel)
        ])
        previews.orientation = .horizontal
        previews.alignment = .centerY
        previews.distribution = .fillEqually
        previews.widthAnchor.constraint(equalToConstant: 420).isActive = true
        addArrangedSubview(previews)

        rangeSlider.widthAnchor.constraint(equalToConstant: 420).isActive = true
        rangeSlider.heightAnchor.constraint(equalToConstant: 30).isActive = true
        rangeSlider.onValuesChanged = { [weak self] range, isFinal in
            self?.updatePreviews(for: range)
            self?.onRangeChanged?(range, isFinal)
        }
        addArrangedSubview(rangeSlider)
        setRange(range)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setRange(_ range: SwitcherIconSizeRange) {
        let normalizedRange = range.normalized
        rangeSlider.setRange(normalizedRange)
        updatePreviews(for: normalizedRange)
    }

    func setControlsEnabled(_ isEnabled: Bool) {
        rangeSlider.isEnabled = isEnabled
        alphaValue = isEnabled ? 1 : 0.50
        rangeSlider.needsDisplay = true
    }

    private func preview(icon: NSImageView, label: NSTextField) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 4

        let iconContainer = NSView()
        iconContainer.translatesAutoresizingMaskIntoConstraints = false
        iconContainer.widthAnchor.constraint(equalToConstant: 76).isActive = true
        iconContainer.heightAnchor.constraint(equalToConstant: 64).isActive = true
        icon.translatesAutoresizingMaskIntoConstraints = false
        iconContainer.addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconContainer.centerYAnchor)
        ])

        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        stack.addArrangedSubview(iconContainer)
        stack.addArrangedSubview(label)
        return stack
    }

    private func updatePreviews(for range: SwitcherIconSizeRange) {
        let baseSize: CGFloat = 44
        let minimumSize = baseSize * CGFloat(range.minimum)
        let maximumSize = baseSize * CGFloat(range.maximum)
        minimumWidthConstraint.constant = minimumSize
        minimumHeightConstraint.constant = minimumSize
        maximumWidthConstraint.constant = maximumSize
        maximumHeightConstraint.constant = maximumSize
        minimumLabel.stringValue = String(format: "Minimum %.2fx", range.minimum)
        maximumLabel.stringValue = String(format: "Maximum %.2fx", range.maximum)
    }
}
