import AppKit

final class SwitcherRowContainerView: NSView {
    let iconFlow = SwitcherIconFlowView()
    var titleHeight: CGFloat = 22
    var titleSpacing: CGFloat = 5
    var iconRowWidth: CGFloat = 224
    var iconFlowHeight: CGFloat = 108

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
        titleHeight + titleSpacing + iconFlowHeight
    }

    override func layout() {
        super.layout()
        layoutContent()
    }

    func layoutContent() {
        let icons = NSRect(
            x: floor((bounds.width - iconRowWidth) / 2),
            y: titleHeight + titleSpacing,
            width: iconRowWidth,
            height: iconFlowHeight
        )
        if iconFlow.frame != icons {
            iconFlow.frame = icons
        }
        iconFlow.layoutTiles()
    }
}

final class SwitcherRowsCanvasView: NSView {
    var spacing = SwitcherLayoutMetrics.Spacing()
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
            CGFloat(max(activeRows.count - 1, 0)) * spacing.rows
        var y = max(spacing.edge, floor((bounds.height - totalRowsHeight) / 2))
        let contentWidth = max(0, bounds.width - spacing.edge * 2)
        let maxTitleWidth = max(40, bounds.width - 28)

        for (index, rowView) in activeRows.enumerated() {
            let rowFrame = NSRect(
                x: spacing.edge,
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

            y += rowView.totalHeight + spacing.rows
        }
    }
}
