import AppKit
import Foundation

final class SwitcherIconViewFactory {
    private unowned let app: AppCoordinator
    private var placementFontCache: [Int: NSFont] = [:]
    private var badgeFontCache: [Int: NSFont] = [:]

    init(app: AppCoordinator) {
        self.app = app
    }

    func configureSwitcherIcon(
        _ tile: SwitcherIconView,
        item: SwitcherItem,
        index: Int,
        rowIndex: Int,
        rowConfigurationID: UUID,
        placementStatus: SwitcherAppPlacementStatus,
        showsGreenAccent: Bool,
        isQuickAccessRow: Bool,
        isCurrentRow: Bool,
        showsOpenWindowAccent: Bool,
        iconScale: CGFloat,
        appearance: SwitcherRowAppearance
    ) {
        let isSelected = rowIndex == app.switcherCoordinator.selectedCollectionIndex &&
            index == app.switcherCoordinator.selectedIndex
        let tileAlpha: CGFloat
        if isQuickAccessRow {
            tileAlpha = showsOpenWindowAccent ? 1 : (item.isRunning ? 0.76 : 0.48)
        } else if !isCurrentRow {
            tileAlpha = 0.36
        } else {
            tileAlpha = 1
        }

        let placementColor: NSColor
        if placementStatus.isMisplaced {
            placementColor = .systemRed
        } else if showsGreenAccent {
            placementColor = .systemGreen
        } else if showsOpenWindowAccent {
            placementColor = SwitcherIconView.everywhereOpenWindowColor
        } else {
            placementColor = .secondaryLabelColor
        }

        let clickTarget = SwitcherIconClickTarget(
            rowConfigurationID: rowConfigurationID,
            item: item
        )

        tile.configure(SwitcherIconTileConfiguration(
            name: item.name,
            image: app.switcherCoordinator.appIdentityLookupController.switcherIcon(for: item),
            imageAlpha: showsOpenWindowAccent || item.isRunning ? 1 : 0.55,
            imageSize: appearance.imageSize * iconScale,
            placementNote: placementStatus.note,
            placementFont: placementFont(size: appearance.placementFontSize, isBold: placementStatus.isMisplaced),
            placementColor: placementColor,
            placementMaxLines: placementStatus.isMisplaced || showsGreenAccent ? 2 : 1,
            badgeText: (isCurrentRow && index < 10) ? String((index + 1) % 10) : nil,
            badgeFont: badgeFont(size: max(8, appearance.placementFontSize - 0.5)),
            tileAlpha: tileAlpha,
            isSelected: isSelected,
            isMisplaced: placementStatus.isMisplaced,
            showsGreenAccent: showsGreenAccent,
            showsEverywhereOpenWindowAccent: showsOpenWindowAccent,
            toolTip: "\(item.name)\n\(placementStatus.detail)",
            accessibilityLabel: placementStatus.note.isEmpty ?
                item.name :
                "\(item.name), \(placementStatus.accessibilityNote)",
            appearance: appearance,
            onClick: { [weak self, clickTarget] in
                self?.app.switcherCoordinator.activationController.activateSwitcherItem(
                    for: clickTarget
                )
            },
            onHover: { [weak self] in
                guard self?.app.switcherCoordinator.selectedCollectionIndex == rowIndex,
                      self?.app.switcherCoordinator.inputSelectionController.shouldHonorSwitcherHover == true else {
                    return
                }
                self?.app.switcherCoordinator.inputSelectionController.selectSwitcherItem(index: index)
            },
            onMouseMoved: { [weak self] event in
                self?.app.switcherCoordinator.inputSelectionController.recordSwitcherMouseMovement(event)
                guard self?.app.switcherCoordinator.selectedCollectionIndex == rowIndex else {
                    return
                }
                self?.app.switcherCoordinator.inputSelectionController.selectSwitcherItem(index: index)
            }
        ))
    }

    private func placementFont(size: CGFloat, isBold: Bool) -> NSFont {
        let key = Int((size * 10).rounded()) * 2 + (isBold ? 1 : 0)
        if let cached = placementFontCache[key] {
            return cached
        }
        let font = NSFont.systemFont(ofSize: size, weight: isBold ? .semibold : .medium)
        placementFontCache[key] = font
        return font
    }

    private func badgeFont(size: CGFloat) -> NSFont {
        let key = Int((size * 10).rounded())
        if let cached = badgeFontCache[key] {
            return cached
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        badgeFontCache[key] = font
        return font
    }
}
