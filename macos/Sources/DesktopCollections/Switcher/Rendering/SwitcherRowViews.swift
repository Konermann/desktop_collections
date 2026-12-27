import AppKit

final class SwitcherRowContainerView: NSView {
    static let titleToFlowSpacing: CGFloat = 5

    let iconFlow = SwitcherIconFlowView()
    /// Most people have sorted all of their apps, so it is only made when it is needed.
    private(set) lazy var unsortedGroup: SwitcherUnsortedGroupView = {
        let group = SwitcherUnsortedGroupView()
        addSubview(group)
        return group
    }()

    var titleHeight: CGFloat = 22
    var iconRowWidth: CGFloat = 224
    var iconFlowHeight: CGFloat = 108
    var unsortedPlacement: SwitcherUnsortedPlacement? {
        didSet {
            if oldValue != nil || unsortedPlacement != nil {
                unsortedGroup.isHidden = unsortedPlacement == nil
            }
        }
    }

    override var isFlipped: Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = true
        addSubview(iconFlow)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    var totalHeight: CGFloat {
        let ownHeight = titleHeight + Self.titleToFlowSpacing + iconFlowHeight
        guard let unsortedPlacement, !unsortedPlacement.isBeside else {
            return ownHeight
        }
        return ownHeight + unsortedPlacement.gap + groupHeight(unsortedPlacement)
    }

    private func groupHeight(_ placement: SwitcherUnsortedPlacement) -> CGFloat {
        titleHeight + Self.titleToFlowSpacing + placement.iconsHeight
    }

    /// The apps of the collection. Together with a group beside them, they are in the middle.
    private var iconsFrame: NSRect {
        let width = unsortedPlacement?.ownWidth ?? iconRowWidth
        let totalWidth = unsortedPlacement?.totalWidth ?? iconRowWidth
        return NSRect(
            x: floor((bounds.width - totalWidth) / 2),
            y: titleHeight + Self.titleToFlowSpacing,
            width: width,
            height: iconFlowHeight
        )
    }

    /// The title is in the middle of the panel, unless a group is beside its apps. Text fields need a bit more
    /// space than their text.
    var titleFrame: NSRect? {
        guard unsortedPlacement?.isBeside == true else {
            return nil
        }
        let icons = iconsFrame
        return NSRect(x: icons.minX - 4, y: 0, width: icons.width + 8, height: titleHeight)
    }

    override func layout() {
        super.layout()
        layoutContent()
    }

    func layoutContent() {
        let icons = iconsFrame
        if iconFlow.frame != icons {
            iconFlow.frame = icons
        }
        iconFlow.layoutTiles()

        guard let unsortedPlacement else {
            return
        }
        let group = NSRect(
            x: unsortedPlacement.isBeside ?
                icons.maxX + unsortedPlacement.gap :
                (bounds.width - unsortedPlacement.groupWidth) / 2,
            y: unsortedPlacement.isBeside ? 0 : icons.maxY + unsortedPlacement.gap,
            width: unsortedPlacement.groupWidth,
            height: groupHeight(unsortedPlacement)
        )
        unsortedGroup.place(in: group)
    }
}

final class SwitcherRowsCanvasView: NSView {
    static let edgeInset: CGFloat = 18
    static let rowSpacing: CGFloat = 10

    var activeRows: [SwitcherRowContainerView] = []
    var activeTitles: [SwitcherLabelField] = []

    override var isFlipped: Bool {
        true
    }

    override func layout() {
        super.layout()
        layoutRowsAndTitles()
    }

    func layoutRowsAndTitles() {
        let totalRowsHeight = activeRows.reduce(CGFloat(0)) { $0 + $1.totalHeight } +
            CGFloat(max(activeRows.count - 1, 0)) * Self.rowSpacing
        var y = max(Self.edgeInset, floor((bounds.height - totalRowsHeight) / 2))
        let contentWidth = max(0, bounds.width - Self.edgeInset * 2)
        let maxTitleWidth = max(40, bounds.width - 28)

        for (index, rowView) in activeRows.enumerated() {
            let rowFrame = NSRect(
                x: Self.edgeInset,
                y: y,
                width: contentWidth,
                height: rowView.totalHeight
            )
            if rowView.frame != rowFrame {
                rowView.frame = rowFrame
            }
            rowView.layoutContent()

            if index < activeTitles.count {
                let titleField = activeTitles[index]
                let titleFrame = rowView.titleFrame?.offsetBy(dx: rowFrame.minX, dy: y) ?? NSRect(
                    x: floor((bounds.width - maxTitleWidth) / 2),
                    y: y,
                    width: maxTitleWidth,
                    height: rowView.titleHeight
                )
                if titleField.frame != titleFrame {
                    titleField.frame = titleFrame
                }
            }

            y += rowView.totalHeight + Self.rowSpacing
        }
    }
}
