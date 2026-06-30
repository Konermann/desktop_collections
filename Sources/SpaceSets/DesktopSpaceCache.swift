import AppKit
import CoreGraphics
import Foundation

extension AppDelegate {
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
        switcherPlacementStatusCache.removeAll()
        switcherPlacementStatusCacheGeneration += 1
    }

    func rawManagedDisplayIdentifier(for display: DisplayInfo, displayIndex: Int) -> String? {
        spaceService.rawManagedDisplayIdentifier(for: display, displayIndex: displayIndex)
    }

    func normalizedManagedDisplayIdentifier(_ identifier: String) -> String {
        spaceService.normalizedManagedDisplayIdentifier(identifier)
    }

    func selectedCollectionTargetSpaceIDs() -> Set<SpaceID> {
        guard let configuration = selectedSwitcherConfiguration else {
            return []
        }
        return targetSpaceIDs(for: configuration)
    }

    func targetSpaceIDs(for configuration: DesktopConfiguration) -> Set<SpaceID> {
        return Set(displays.compactMap { display in
            guard let desktopNumber = configuration.assignments[display.id] else {
                return nil
            }
            return desktopSpaceIDByDisplayID[display.id]?[desktopNumber]
        })
    }

    var selectedSwitcherConfiguration: DesktopConfiguration? {
        guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
            return selectedConfiguration
        }
        let row = switcherRows[selectedSwitcherCollectionIndex]
        return row.isEverywhereRow ? selectedConfiguration : row.configuration
    }

    func targetSpaceID(forWindowCurrentSpaceIDs currentSpaceIDs: [SpaceID], configuration: DesktopConfiguration) -> SpaceID? {
        for currentSpaceID in currentSpaceIDs {
            guard let managedDisplayIdentifier = try? spacesAPI.spaceDisplay(currentSpaceID),
                  let displayID = managedDisplayIDByDisplayID.first(where: { $0.value == managedDisplayIdentifier })?.key,
                  let desktopNumber = configuration.assignments[displayID],
                  let targetSpaceID = desktopSpaceIDByDisplayID[displayID]?[desktopNumber] else {
                continue
            }
            return targetSpaceID
        }
        return nil
    }
}
