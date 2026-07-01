import AppKit
import Foundation

extension AppCoordinator {
    func installScreenParametersObserver() {
        guard screenParametersObserver == nil else {
            return
        }

        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reloadDisplays()
            self?.refreshAll()
        }
    }

    func refreshDesktopSpaceCache() {
        invalidateSwitcherPlacementStatusCache()

        do {
            try spaceService.refreshDesktopSpaceCache(settings: settings)
        } catch {
            NSLog("SpaceSets could not refresh desktop/space cache: \(error.localizedDescription)")
        }
    }

    func invalidateSwitcherPlacementStatusCache() {
        switcherPlacementService.invalidateCache()
    }

}
