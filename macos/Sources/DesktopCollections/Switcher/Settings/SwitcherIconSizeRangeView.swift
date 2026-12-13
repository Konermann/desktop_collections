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
        case .usage: "Usage-based app icon size range"
        case .fitToSpace: "Fit-to-space app icon size range"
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
        setAccessibilityValue(String(format: "%.2fx to %.2fx", range.minimum, range.maximum))
    }
}

final class SwitcherIconSizingSettingsView: NSStackView {
    var onUsageRangeChanged: ((SwitcherIconSizeRange, Bool) -> Void)?
    var onFitToSpaceRangeChanged: ((SwitcherIconSizeRange, Bool) -> Void)?

    private let usageSlider: SwitcherIconSizeRangeSlider
    private let fitToSpaceSlider: SwitcherIconSizeRangeSlider
    private let previewTitle = copyableLabel("")
    private let minimumLabel = copyableLabel("")
    private let maximumLabel = copyableLabel("")
    private let usageRangeLabel = copyableLabel("")
    private let fitToSpaceRangeLabel = copyableLabel("")
    private let minimumIcon = NSImageView()
    private let maximumIcon = NSImageView()
    private var minimumWidthConstraint: NSLayoutConstraint!
    private var minimumHeightConstraint: NSLayoutConstraint!
    private var maximumWidthConstraint: NSLayoutConstraint!
    private var maximumHeightConstraint: NSLayoutConstraint!
    private var usageSection: NSView!
    private var fitToSpaceSection: NSView!
    private var previewedPurpose = SwitcherIconSizingPurpose.usage

    init(usageRange: SwitcherIconSizeRange, fitToSpaceRange: SwitcherIconSizeRange) {
        usageSlider = SwitcherIconSizeRangeSlider(purpose: .usage, range: usageRange)
        fitToSpaceSlider = SwitcherIconSizeRangeSlider(purpose: .fitToSpace, range: fitToSpaceRange)
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 8

        previewTitle.font = .systemFont(ofSize: 11, weight: .semibold)
        previewTitle.textColor = .secondaryLabelColor
        addArrangedSubview(previewTitle)
        addArrangedSubview(makePreviews())

        fitToSpaceSection = makeRangeSection(
            title: "Fit-to-space range",
            valueLabel: fitToSpaceRangeLabel,
            slider: fitToSpaceSlider
        )
        usageSection = makeRangeSection(
            title: "Usage-based range",
            valueLabel: usageRangeLabel,
            slider: usageSlider
        )
        addArrangedSubview(fitToSpaceSection)
        addArrangedSubview(usageSection)

        fitToSpaceSlider.onValuesChanged = { [weak self] range, isFinal in
            self?.previewedPurpose = .fitToSpace
            self?.updateFitToSpaceRange(range)
            self?.onFitToSpaceRangeChanged?(range, isFinal)
        }
        usageSlider.onValuesChanged = { [weak self] range, isFinal in
            self?.previewedPurpose = .usage
            self?.updateUsageRange(range)
            self?.onUsageRangeChanged?(range, isFinal)
        }
        setUsageRange(usageRange)
        setFitToSpaceRange(fitToSpaceRange)
        updatePreview(for: usageSlider.range, purpose: .usage)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setUsageRange(_ range: SwitcherIconSizeRange) {
        usageSlider.setRange(range)
        updateUsageRange(usageSlider.range)
    }

    func setFitToSpaceRange(_ range: SwitcherIconSizeRange) {
        fitToSpaceSlider.setRange(range)
        updateFitToSpaceRange(fitToSpaceSlider.range)
    }

    func setUsageControlsEnabled(_ isEnabled: Bool) {
        usageSlider.isEnabled = isEnabled
        usageSection.alphaValue = isEnabled ? 1 : 0.50
        usageSlider.needsDisplay = true
    }

    func setFitToSpaceControlsEnabled(_ isEnabled: Bool) {
        fitToSpaceSlider.isEnabled = isEnabled
        fitToSpaceSection.alphaValue = isEnabled ? 1 : 0.50
        fitToSpaceSlider.needsDisplay = true
    }

    private func makePreviews() -> NSView {
        let baseIconSize = SwitcherLayoutEngine.rowAppearance(isCurrent: true).imageSize
        let demoIcon = NSApp.applicationIconImage
            ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        minimumIcon.image = demoIcon
        maximumIcon.image = demoIcon
        let normalIcon = NSImageView(image: demoIcon)
        [minimumIcon, normalIcon, maximumIcon].forEach {
            $0.imageScaling = .scaleProportionallyUpOrDown
        }

        minimumWidthConstraint = minimumIcon.widthAnchor.constraint(equalToConstant: baseIconSize)
        minimumHeightConstraint = minimumIcon.heightAnchor.constraint(equalToConstant: baseIconSize)
        maximumWidthConstraint = maximumIcon.widthAnchor.constraint(equalToConstant: baseIconSize)
        maximumHeightConstraint = maximumIcon.heightAnchor.constraint(equalToConstant: baseIconSize)
        NSLayoutConstraint.activate([
            minimumWidthConstraint,
            minimumHeightConstraint,
            maximumWidthConstraint,
            maximumHeightConstraint,
            normalIcon.widthAnchor.constraint(equalToConstant: baseIconSize),
            normalIcon.heightAnchor.constraint(equalToConstant: baseIconSize)
        ])

        let previews = NSStackView(views: [
            preview(icon: minimumIcon, label: minimumLabel),
            preview(icon: normalIcon, label: copyableLabel("Normal 1.00x")),
            preview(icon: maximumIcon, label: maximumLabel)
        ])
        previews.orientation = .horizontal
        previews.alignment = .centerY
        previews.distribution = .fillEqually
        previews.widthAnchor.constraint(equalToConstant: 620).isActive = true
        return previews
    }

    private func makeRangeSection(
        title: String,
        valueLabel: NSTextField,
        slider: SwitcherIconSizeRangeSlider
    ) -> NSView {
        let stack = intrinsicHeightVerticalStack(spacing: 3)
        let header = horizontalRow()
        let titleLabel = copyableLabel(title)
        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        valueLabel.textColor = .secondaryLabelColor
        header.addArrangedSubview(titleLabel)
        header.addArrangedSubview(NSView())
        header.addArrangedSubview(valueLabel)
        header.widthAnchor.constraint(equalToConstant: 620).isActive = true
        stack.addArrangedSubview(header)
        slider.widthAnchor.constraint(equalToConstant: 620).isActive = true
        slider.heightAnchor.constraint(equalToConstant: 30).isActive = true
        stack.addArrangedSubview(slider)
        return stack
    }

    private func preview(icon: NSImageView, label: NSTextField) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 4

        let iconContainer = NSView()
        iconContainer.translatesAutoresizingMaskIntoConstraints = false
        iconContainer.widthAnchor.constraint(equalToConstant: 200).isActive = true
        iconContainer.heightAnchor.constraint(equalToConstant: 200).isActive = true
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

    private func updateUsageRange(_ range: SwitcherIconSizeRange) {
        usageRangeLabel.stringValue = rangeText(range)
        if previewedPurpose == .usage {
            updatePreview(for: range, purpose: .usage)
        }
    }

    private func updateFitToSpaceRange(_ range: SwitcherIconSizeRange) {
        fitToSpaceRangeLabel.stringValue = rangeText(range)
        if previewedPurpose == .fitToSpace {
            updatePreview(for: range, purpose: .fitToSpace)
        }
    }

    private func updatePreview(
        for range: SwitcherIconSizeRange,
        purpose: SwitcherIconSizingPurpose
    ) {
        let baseSize = SwitcherLayoutEngine.rowAppearance(isCurrent: true).imageSize
        minimumWidthConstraint.constant = baseSize * CGFloat(range.minimum)
        minimumHeightConstraint.constant = baseSize * CGFloat(range.minimum)
        maximumWidthConstraint.constant = baseSize * CGFloat(range.maximum)
        maximumHeightConstraint.constant = baseSize * CGFloat(range.maximum)
        minimumLabel.stringValue = String(format: "Minimum %.2fx", range.minimum)
        maximumLabel.stringValue = String(format: "Maximum %.2fx", range.maximum)
        previewTitle.stringValue = purpose == .usage ?
            "Previewing usage-based sizing" :
            "Previewing fit-to-space sizing"
    }

    private func rangeText(_ range: SwitcherIconSizeRange) -> String {
        String(format: "%.2fx - %.2fx", range.minimum, range.maximum)
    }
}
