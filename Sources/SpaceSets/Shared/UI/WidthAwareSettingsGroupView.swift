import AppKit

final class WidthAwareSettingsGroupView: NSView {
    private enum Metrics {
        static let horizontalPadding: CGFloat = 14
        static let topPadding: CGFloat = 10
        static let titleHeight: CGFloat = 18
        static let titleSpacing: CGFloat = 8
        static let bottomPadding: CGFloat = 12
        static let minimumHeight: CGFloat = 64
    }

    private let titleLabel: NSTextField
    private let contentStack: NSStackView
    private var managedHeightConstraint: NSLayoutConstraint!
    private var measuredHeight = Metrics.minimumHeight
    private var isMeasuring = false

    override var isFlipped: Bool {
        true
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: measuredHeight)
    }

    init(title: String, contentStack: NSStackView) {
        self.titleLabel = copyableLabel(title)
        self.contentStack = contentStack
        super.init(frame: .zero)
        configure()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = abs(newSize.width - frame.width) > 0.5
        super.setFrameSize(newSize)
        if widthChanged {
            refreshLayoutForCurrentWidth()
        }
    }

    override func layout() {
        super.layout()
        refreshLayoutForCurrentWidth()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateLayerColors()
    }

    func refreshLayoutForCurrentWidth() {
        guard !isMeasuring else {
            return
        }

        let width = max(bounds.width, 1)
        let contentWidth = max(width - (Metrics.horizontalPadding * 2), 1)
        isMeasuring = true

        titleLabel.frame = NSRect(
            x: Metrics.horizontalPadding,
            y: Metrics.topPadding,
            width: contentWidth,
            height: Metrics.titleHeight
        )

        let contentOriginY = Metrics.topPadding + Metrics.titleHeight + Metrics.titleSpacing
        contentStack.frame = NSRect(
            x: Metrics.horizontalPadding,
            y: contentOriginY,
            width: contentWidth,
            height: max(contentStack.frame.height, 1)
        )
        contentStack.invalidateIntrinsicContentSize()
        contentStack.needsLayout = true
        contentStack.layoutSubtreeIfNeeded()

        let contentHeight = ceil(contentStack.fittingSize.height)
        contentStack.frame.size.height = contentHeight
        contentStack.needsLayout = true
        contentStack.layoutSubtreeIfNeeded()

        let desiredHeight = max(
            Metrics.minimumHeight,
            contentOriginY + contentHeight + Metrics.bottomPadding
        )
        let heightChanged = abs(desiredHeight - measuredHeight) > 0.5
        if heightChanged {
            measuredHeight = desiredHeight
            managedHeightConstraint.constant = desiredHeight
            invalidateIntrinsicContentSize()
            superview?.invalidateIntrinsicContentSize()
            superview?.needsLayout = true
        }

        isMeasuring = false
        if heightChanged {
            (enclosingScrollView as? TabScrollView)?.scheduleDocumentRelayout()
        }
    }

    private func configure() {
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        updateLayerColors()

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        addSubview(titleLabel)

        contentStack.translatesAutoresizingMaskIntoConstraints = true
        addSubview(contentStack)

        managedHeightConstraint = heightAnchor.constraint(equalToConstant: measuredHeight)
        managedHeightConstraint.priority = .required
        managedHeightConstraint.isActive = true
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
    }

    private func updateLayerColors() {
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.35).cgColor
    }
}
