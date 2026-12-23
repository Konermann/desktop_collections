import AppKit
import Foundation

final class DesktopCollectionsButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

final class TabDocumentView: NSView {
    weak var contentStack: NSStackView?

    override var isFlipped: Bool {
        true
    }

    func preferredHeight(for width: CGFloat) -> CGFloat {
        let availableWidth = max(width - 32, 1)
        contentStack?.invalidateIntrinsicContentSize()
        contentStack?.frame.size.width = availableWidth
        contentStack?.needsLayout = true
        contentStack?.layoutSubtreeIfNeeded()
        refreshWidthAwareSettingsGroups()
        contentStack?.invalidateIntrinsicContentSize()
        contentStack?.needsLayout = true
        contentStack?.layoutSubtreeIfNeeded()
        return ceil((contentStack?.fittingSize.height ?? 0) + 32)
    }

    private func refreshWidthAwareSettingsGroups() {
        contentStack?.arrangedSubviews
            .compactMap { $0 as? WidthAwareSettingsGroupView }
            .forEach { $0.refreshLayoutForCurrentWidth() }
    }
}

final class TabScrollView: NSScrollView {
    private var documentRelayoutGeneration = 0
    private var lastViewportWidth: CGFloat = 0

    override func layout() {
        super.layout()
        let width = contentView.bounds.width
        guard width > 1, abs(width - lastViewportWidth) > 0.5 else {
            return
        }

        lastViewportWidth = width
        if let document = documentView as? TabDocumentView {
            document.frame.size.width = width
            document.needsLayout = true
        }
        scheduleDocumentRelayout(delay: window?.inLiveResize == true ? 0.08 : 0)
    }

    func scheduleDocumentRelayout(delay: TimeInterval = 0) {
        documentRelayoutGeneration &+= 1
        let generation = documentRelayoutGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else {
                return
            }
            guard generation == self.documentRelayoutGeneration else {
                return
            }
            self.relayoutDocument()
        }
    }

    func relayoutDocument() {
        documentRelayoutGeneration &+= 1
        guard let document = documentView as? TabDocumentView else {
            return
        }

        let width = contentView.bounds.width
        guard width > 1 else {
            return
        }

        let requestedScrollOrigin = contentView.bounds.origin
        lastViewportWidth = width
        let provisionalHeight = max(document.frame.height, contentView.bounds.height)
        if abs(document.frame.width - width) > 0.5 {
            document.frame = NSRect(x: 0, y: 0, width: width, height: provisionalHeight)
        }
        document.needsLayout = true
        document.layoutSubtreeIfNeeded()

        let height = max(contentView.bounds.height, document.preferredHeight(for: width))
        document.frame = NSRect(x: 0, y: 0, width: width, height: height)
        document.needsLayout = true
        document.layoutSubtreeIfNeeded()

        let maximumOrigin = NSPoint(
            x: max(0, document.frame.width - contentView.bounds.width),
            y: max(0, document.frame.height - contentView.bounds.height)
        )
        contentView.scroll(to: NSPoint(
            x: min(max(requestedScrollOrigin.x, 0), maximumOrigin.x),
            y: min(max(requestedScrollOrigin.y, 0), maximumOrigin.y)
        ))
        reflectScrolledClipView(contentView)
        document.needsDisplay = true
    }
}

func monitorLabel(forDisplayAt index: Int) -> String {
    "M\(index + 1)"
}

func monitorLabel(for screen: NSScreen) -> String {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    guard let targetID = (screen.deviceDescription[key] as? NSNumber)?.uint32Value,
          let index = NSScreen.screens.firstIndex(where: { candidate in
              (candidate.deviceDescription[key] as? NSNumber)?.uint32Value == targetID
          }) else {
        return "M?"
    }
    return monitorLabel(forDisplayAt: index)
}

func monitorNumberBadge(_ number: Int) -> NSTextField {
    let badge = NSTextField(labelWithString: String(number))
    badge.alignment = .center
    badge.font = .boldSystemFont(ofSize: 9)
    badge.textColor = .white
    badge.wantsLayer = true
    badge.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
    badge.layer?.cornerRadius = 7
    badge.translatesAutoresizingMaskIntoConstraints = false
    badge.widthAnchor.constraint(equalToConstant: 14).isActive = true
    badge.heightAnchor.constraint(equalToConstant: 14).isActive = true
    return badge
}

func monitorIdentifierView(display: DisplayInfo, index: Int) -> NSView {
    let container = NSView()
    container.translatesAutoresizingMaskIntoConstraints = false
    container.toolTip = display.name

    let badge = monitorNumberBadge(index + 1)
    container.addSubview(badge)

    let label = copyableLabel(monitorLabel(forDisplayAt: index))
    label.font = .systemFont(ofSize: 13, weight: .semibold)
    label.toolTip = display.name
    label.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(label)

    NSLayoutConstraint.activate([
        container.widthAnchor.constraint(equalToConstant: 92),
        container.heightAnchor.constraint(equalToConstant: 26),
        badge.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        badge.topAnchor.constraint(equalTo: container.topAnchor),
        label.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 7),
        label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        label.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor)
    ])
    return container
}

func copyableLabel(_ title: String) -> NSTextField {
    let label = NSTextField(labelWithString: title)
    label.isSelectable = true
    return label
}

func singleLineTextField(_ value: String, width: CGFloat) -> NSTextField {
    let field = NSTextField(string: value)
    field.cell?.usesSingleLineMode = true
    field.lineBreakMode = .byTruncatingTail
    field.widthAnchor.constraint(equalToConstant: width).isActive = true
    return field
}

func sectionTitle(_ title: String) -> NSTextField {
    let label = copyableLabel(title)
    label.font = .boldSystemFont(ofSize: 15)
    return label
}

func addSettingsGroup(
    title: String,
    description: String,
    to rootStack: NSStackView,
    usesWidthAwareLayout: Bool = false,
    content: (NSStackView) -> Void
) {
    let contentStack = intrinsicHeightVerticalStack(spacing: 10)
    let descriptionLabel = copyableLabel(description)
    descriptionLabel.font = .systemFont(ofSize: 12)
    descriptionLabel.textColor = .secondaryLabelColor
    descriptionLabel.maximumNumberOfLines = 0
    descriptionLabel.lineBreakMode = .byWordWrapping
    contentStack.addArrangedSubview(descriptionLabel)
    descriptionLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
    content(contentStack)

    if usesWidthAwareLayout {
        let group = WidthAwareSettingsGroupView(title: title, contentStack: contentStack)
        rootStack.addArrangedSubview(group)
        group.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true
        return
    }

    // A box with its own colors does not draw a title.
    let titleLabel = copyableLabel(title)
    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    contentStack.insertArrangedSubview(titleLabel, at: 0)
    contentStack.setCustomSpacing(4, after: titleLabel)

    let box = NSBox()
    box.boxType = .custom
    box.titlePosition = .noTitle
    box.borderColor = .separatorColor
    box.cornerRadius = 6
    box.fillColor = NSColor.controlBackgroundColor.withAlphaComponent(0.35)
    box.contentViewMargins = NSSize(width: 14, height: 12)
    box.contentView = contentStack
    box.setContentHuggingPriority(.required, for: .vertical)
    rootStack.addArrangedSubview(box)
    box.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true
}

func makeTabStack() -> NSStackView {
    let stack = intrinsicHeightVerticalStack(spacing: 12)
    stack.translatesAutoresizingMaskIntoConstraints = false
    return stack
}

func makeTabContainer(_ stack: NSStackView) -> NSView {
    let scrollView = TabScrollView()
    scrollView.autoresizingMask = [.width, .height]
    scrollView.borderType = .noBorder
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.verticalScrollElasticity = .none
    scrollView.horizontalScrollElasticity = .none

    let container = TabDocumentView()
    container.contentStack = stack
    scrollView.documentView = container

    container.addSubview(stack)

    NSLayoutConstraint.activate([
        stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
        stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
        stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16)
    ])

    scrollView.relayoutDocument()
    return scrollView
}

func formLabel(_ title: String) -> NSTextField {
    let label = copyableLabel(title)
    label.alignment = .right
    label.widthAnchor.constraint(equalToConstant: 96).isActive = true
    return label
}

func horizontalRow() -> NSStackView {
    let row = NSStackView()
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 8
    return row
}

func intrinsicHeightVerticalStack(spacing: CGFloat) -> NSStackView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = spacing
    stack.setContentHuggingPriority(.required, for: .vertical)
    stack.setContentCompressionResistancePriority(.required, for: .vertical)
    return stack
}

func arrangedContentHeight(_ stack: NSStackView) -> CGFloat {
    let visibleViews = stack.arrangedSubviews.filter { !$0.isHidden }
    let viewHeight = visibleViews.reduce(CGFloat.zero) { $0 + $1.fittingSize.height }
    let spacingHeight = CGFloat(max(visibleViews.count - 1, 0)) * stack.spacing
    return ceil(viewHeight + spacingHeight)
}

func settingsSwitch(target: AnyObject? = nil, action: Selector? = nil) -> NSSwitch {
    let control = NSSwitch(frame: .zero)
    control.target = target
    control.action = action
    control.setContentHuggingPriority(.required, for: .horizontal)
    control.setContentCompressionResistancePriority(.required, for: .horizontal)
    return control
}

func switchRow(_ title: String, switchControl: NSSwitch, toolTip: String? = nil) -> NSStackView {
    let row = horizontalRow()
    let label = copyableLabel(title)
    label.toolTip = toolTip
    switchControl.toolTip = toolTip
    row.addArrangedSubview(switchControl)
    row.addArrangedSubview(label)
    return row
}

func shortcutField() -> ShortcutField {
    let field = ShortcutField(frame: .zero)
    field.widthAnchor.constraint(equalToConstant: 220).isActive = true
    field.heightAnchor.constraint(equalToConstant: 30).isActive = true
    return field
}
