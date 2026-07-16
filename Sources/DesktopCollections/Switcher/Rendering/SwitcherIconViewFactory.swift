import AppKit
import Foundation

final class SwitcherIconViewFactory {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func makeSwitcherIcon(
        item: SwitcherItem,
        index: Int,
        rowIndex: Int,
        placementStatus: SwitcherAppPlacementStatus,
        isUnexpectedlyPresent: Bool,
        isQuickAccessRow: Bool,
        isCurrentRow: Bool,
        showsOpenWindowAccent: Bool,
        iconScale: CGFloat,
        appearance: SwitcherRowAppearance
    ) -> NSView {
        let tile = SwitcherIconView()
        tile.isSelected = rowIndex == app.switcherCoordinator.selectedCollectionIndex &&
            index == app.switcherCoordinator.selectedIndex
        tile.isMisplaced = placementStatus.isMisplaced
        tile.isUnexpectedlyPresent = isUnexpectedlyPresent
        tile.showsEverywhereOpenWindowAccent = showsOpenWindowAccent
        if !isCurrentRow {
            tile.alphaValue = isQuickAccessRow ?
                (showsOpenWindowAccent ? 1 : (item.isRunning ? 0.72 : 0.46)) :
                0.36
        }
        tile.onClick = { [weak self] in
            guard let self,
                  self.app.switcherCoordinator.rows.indices.contains(rowIndex) else {
                return
            }
            if self.app.switcherCoordinator.selectedCollectionIndex != rowIndex {
                self.app.switcherCoordinator.inputSelectionController.rememberSelectedSwitcherIndexForCurrentCollection()
                self.app.switcherCoordinator.selectedCollectionIndex = rowIndex
                self.app.switcherCoordinator.selectedIndex = index
                self.app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
            } else {
                self.app.switcherCoordinator.inputSelectionController.selectSwitcherItem(index: index)
            }
            self.app.switcherCoordinator.activationController.activateSwitcherItem(at: index)
        }
        tile.onHover = { [weak self] in
            guard self?.app.switcherCoordinator.selectedCollectionIndex == rowIndex,
                  self?.app.switcherCoordinator.inputSelectionController.shouldHonorSwitcherHover == true else {
                return
            }
            self?.app.switcherCoordinator.inputSelectionController.selectSwitcherItem(index: index)
        }
        tile.onMouseMoved = { [weak self] event in
            self?.app.switcherCoordinator.inputSelectionController.recordSwitcherMouseMovement(event)
            guard self?.app.switcherCoordinator.selectedCollectionIndex == rowIndex else {
                return
            }
            self?.app.switcherCoordinator.inputSelectionController.selectSwitcherItem(index: index)
        }
        tile.translatesAutoresizingMaskIntoConstraints = true
        tile.toolTip = "\(item.name)\n\(placementStatus.detail)"

        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .centerX
        content.spacing = appearance.contentSpacing
        content.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(content)

        let imageView = NSImageView()
        imageView.image = app.switcherCoordinator.appIdentityLookupController.switcherIcon(for: item)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.alphaValue = showsOpenWindowAccent || item.isRunning ? 1 : 0.55
        let imageSize = appearance.imageSize * iconScale
        imageView.widthAnchor.constraint(equalToConstant: imageSize).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: imageSize).isActive = true
        content.addArrangedSubview(imageView)

        let nameLabel = NSTextField(labelWithString: item.name)
        nameLabel.font = appearance.appNameFont
        nameLabel.textColor = .labelColor
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.maximumNumberOfLines = 1
        nameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: appearance.appNameLabelWidth).isActive = true
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        content.addArrangedSubview(nameLabel)

        let placementLabel = NSTextField(labelWithString: placementStatus.note)
        placementLabel.font = .systemFont(
            ofSize: appearance.placementFontSize,
            weight: placementStatus.isMisplaced ? .semibold : .medium
        )
        if placementStatus.isMisplaced {
            placementLabel.textColor = .systemRed
        } else if isUnexpectedlyPresent {
            placementLabel.textColor = .systemGreen
        } else if showsOpenWindowAccent {
            placementLabel.textColor = SwitcherIconView.everywhereOpenWindowColor
        } else {
            placementLabel.textColor = .secondaryLabelColor
        }
        placementLabel.alignment = .center
        placementLabel.lineBreakMode = .byTruncatingTail
        placementLabel.maximumNumberOfLines = placementStatus.isMisplaced || isUnexpectedlyPresent ? 2 : 1
        placementLabel.widthAnchor.constraint(lessThanOrEqualToConstant: appearance.placementLabelWidth).isActive = true
        placementLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        content.addArrangedSubview(placementLabel)

        NSLayoutConstraint.activate([
            content.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            content.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
        ])

        return tile
    }
}
