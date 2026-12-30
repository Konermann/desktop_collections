import AppKit
import Foundation

final class SwitcherIconViewFactory {
    private unowned let app: AppCoordinator
    private var noteFontCache: [Int: NSFont] = [:]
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
        status: SwitcherAppPlacementStatus,
        isQuickAccessRow: Bool,
        isCurrentRow: Bool,
        iconScale: CGFloat,
        appearance: SwitcherRowAppearance
    ) {
        let isSelected = rowIndex == app.switcherCoordinator.selectedCollectionIndex &&
            index == app.switcherCoordinator.selectedIndex
        let tileAlpha: CGFloat
        if isQuickAccessRow {
            tileAlpha = status.mark == .blue ? 1 : (item.isRunning ? 0.76 : 0.48)
        } else if !isCurrentRow {
            tileAlpha = appearance.dimmed
        } else {
            tileAlpha = 1
        }

        let clickTarget = SwitcherIconClickTarget(
            rowConfigurationID: rowConfigurationID,
            item: item
        )

        tile.configure(SwitcherIconTileConfiguration(
            name: item.name,
            image: app.switcherCoordinator.appIdentityLookupController.switcherIcon(for: item),
            imageAlpha: status.mark == .blue || item.isRunning ? 1 : 0.55,
            imageSize: appearance.imageSize * iconScale,
            note: status.note,
            noteFont: noteFont(size: appearance.placementFontSize, isBold: status.mark == .red),
            mark: status.mark,
            badgeText: (isCurrentRow && index < 10 && appearance.hasLabels) ? String((index + 1) % 10) : nil,
            badgeFont: badgeFont(size: max(8, appearance.placementFontSize - 0.5)),
            tileAlpha: tileAlpha,
            isSelected: isSelected,
            toolTip: { [item.name, status.detail].filter { !$0.isEmpty }.joined(separator: "\n") },
            accessibilityLabel: { [item.name, status.note].filter { !$0.isEmpty }.joined(separator: ", ") },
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

    private func noteFont(size: CGFloat, isBold: Bool) -> NSFont {
        let key = Int((size * 10).rounded()) * 2 + (isBold ? 1 : 0)
        if let cached = noteFontCache[key] {
            return cached
        }
        let font = NSFont.systemFont(ofSize: size, weight: isBold ? .semibold : .medium)
        noteFontCache[key] = font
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
