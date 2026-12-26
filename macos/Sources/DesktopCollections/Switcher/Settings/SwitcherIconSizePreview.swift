import AppKit

/// How large app icons are in the switcher, in points.
struct SwitcherIconSizePreview: Equatable {
    /// What else decides about the size, for example "Work with 7 apps on this display".
    var place: String?
    var rarelyUsed: CGFloat
    var normal: CGFloat
    var oftenUsed: CGFloat

    /// The appearance has to come from the layout of the switcher, so the sizes are the real ones.
    init(appearance: SwitcherRowAppearance, usageRange: SwitcherIconSizeRange?, place: String?) {
        let textHeight = appearance.textHeight(
            noteHeight: SwitcherRowAppearance.lineHeight(appearance.noteFont)
        )
        func size(_ scale: Double) -> CGFloat {
            appearance.iconSize(
                wanted: appearance.imageSize * CGFloat(scale),
                tileHeight: appearance.itemSize.height,
                textHeight: textHeight
            )
        }
        self.place = place
        normal = size(SwitcherIconSizeRange.normalScale)
        rarelyUsed = usageRange.map { size($0.minimum) } ?? normal
        oftenUsed = usageRange.map { size($0.maximum) } ?? normal
    }
}

/// Icons with the sizes that they have in the switcher.
final class SwitcherIconSizePreviewView: NSStackView {
    static let width: CGFloat = 620
    /// Larger icons are drawn smaller here, and the text says so.
    private static let maximumIconSize: CGFloat = 200

    private let title = copyableLabel("")
    private let rarelyUsed = Column()
    private let normal = Column()
    private let oftenUsed = Column()

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 6
        title.font = .systemFont(ofSize: 11)
        title.textColor = .secondaryLabelColor
        addArrangedSubview(title)

        let columns = NSStackView(views: [rarelyUsed, normal, oftenUsed])
        columns.distribution = .fillEqually
        columns.alignment = .lastBaseline
        columns.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
        addArrangedSubview(columns)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ preview: SwitcherIconSizePreview) {
        title.stringValue = ["As large as in the switcher", preview.place]
            .compactMap { $0 }
            .joined(separator: " for ") + "."
        let dependsOnUse = preview.rarelyUsed != preview.oftenUsed
        rarelyUsed.isHidden = !dependsOnUse
        oftenUsed.isHidden = !dependsOnUse
        rarelyUsed.show(preview.rarelyUsed, name: "Rarely used")
        normal.show(preview.normal, name: dependsOnUse ? "Sometimes used" : "All apps")
        oftenUsed.show(preview.oftenUsed, name: "Often used")
    }

    private final class Column: NSStackView {
        private let icon = NSImageView()
        private let label = copyableLabel("")
        private let iconSize: NSLayoutConstraint

        init() {
            iconSize = icon.widthAnchor.constraint(equalToConstant: 64)
            super.init(frame: .zero)
            orientation = .vertical
            alignment = .centerX
            spacing = 4
            setHuggingPriority(.required, for: .vertical)

            icon.image = NSApp.applicationIconImage ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
            icon.imageScaling = .scaleProportionallyUpOrDown
            NSLayoutConstraint.activate([icon.heightAnchor.constraint(equalTo: icon.widthAnchor), iconSize])
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            label.textColor = .secondaryLabelColor
            label.alignment = .center
            addArrangedSubview(icon)
            addArrangedSubview(label)
        }

        required init(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func show(_ size: CGFloat, name: String) {
            let shown = min(size, SwitcherIconSizePreviewView.maximumIconSize)
            iconSize.constant = shown
            label.stringValue = "\(name), \(Int(size.rounded())) pt" + (shown < size ? " (shown smaller)" : "")
        }
    }
}
