import AppKit

final class SwitcherRowContainerView: NSView {
    let iconFlow = SwitcherIconFlowView()
    var titleHeight: CGFloat = 22
    var iconRowWidth: CGFloat = 224
    var iconFlowHeight: CGFloat = 108
    static let titleToFlowSpacing: CGFloat = 5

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
        titleHeight + Self.titleToFlowSpacing + iconFlowHeight
    }

    override func layout() {
        super.layout()
        layoutContent()
    }

    func layoutContent() {
        let targetFrame = NSRect(
            x: floor((bounds.width - iconRowWidth) / 2),
            y: titleHeight + Self.titleToFlowSpacing,
            width: iconRowWidth,
            height: iconFlowHeight
        )
        if iconFlow.frame != targetFrame {
            iconFlow.frame = targetFrame
        }
        iconFlow.layoutTiles()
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
                let titleFrame = NSRect(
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
