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
        desktopSpaceIDByDisplayID.removeAll()
        managedDisplayIDByDisplayID.removeAll()
        invalidateSwitcherPlacementStatusCache()

        guard !displays.isEmpty else {
            return
        }

        do {
            let managedDisplays = try spacesAPI.managedDisplaySpaces()
            let collectionCount = max(
                settings.configurations.count,
                SettingsStore.defaultCollectionCount(displays: displays),
                1
            )

            for (displayIndex, display) in displays.enumerated() {
                guard let rawManagedIdentifier = rawManagedDisplayIdentifier(for: display, displayIndex: displayIndex),
                      let managedDisplay = managedDisplays.first(where: { $0.displayIdentifier == rawManagedIdentifier }) else {
                    continue
                }

                managedDisplayIDByDisplayID[display.id] = normalizedManagedDisplayIdentifier(rawManagedIdentifier)
                let userSpaces = managedDisplay.spaces.filter { $0.kind == .user }
                desktopSpaceIDByDisplayID[display.id] = Dictionary(uniqueKeysWithValues: userSpaces.enumerated().map { spaceIndex, space in
                    let desktopNumber = SettingsStore.defaultDesktopNumber(
                        displayIndex: displayIndex,
                        collectionIndex: spaceIndex,
                        collectionCount: collectionCount
                    )
                    return (desktopNumber, space.id)
                })
            }
        } catch {
            NSLog("SpaceSets could not refresh desktop/space cache: \(error.localizedDescription)")
        }
    }

    func invalidateSwitcherPlacementStatusCache() {
        switcherPlacementStatusCache.removeAll()
        switcherPlacementStatusCacheGeneration += 1
    }

    func rawManagedDisplayIdentifier(for display: DisplayInfo, displayIndex: Int) -> String? {
        if !spacesAPI.screensHaveSeparateSpaces() {
            return displayIndex == 0 ? "Main" : nil
        }

        guard let directDisplayID = CGDirectDisplayID(display.id),
              let uuid = displayUUIDString(for: directDisplayID) else {
            return nil
        }
        return uuid
    }

    func normalizedManagedDisplayIdentifier(_ identifier: String) -> String {
        if identifier == "Main",
           let screen = NSScreen.main,
           let displayID = screenCGDisplayID(screen),
           let uuid = displayUUIDString(for: displayID) {
            return uuid
        }
        return identifier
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
