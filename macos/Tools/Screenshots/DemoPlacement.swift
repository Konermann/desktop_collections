import AppKit

/// The desktops of the demo story and the windows on them, the way the app gets them from macOS.
enum DemoPlacement {
    private static let firstProcessID: pid_t = 90_000

    /// The running app at a position in `DemoStory.apps`.
    static func application(at index: Int) -> DemoApplication {
        let demoApp = DemoStory.apps[index]
        return DemoApplication(
            processIdentifier: firstProcessID + pid_t(index),
            bundleURL: DemoStory.bundleURL(for: demoApp).resolvingSymlinksInPath(),
            name: demoApp.name
        )
    }

    static func addDesktops(to app: AppCoordinator) {
        for display in DemoStory.Display.allCases {
            app.managedDisplayIDByDisplayID[display.rawValue] = display.rawValue
            app.desktopSpaceIDByDisplayID[display.rawValue] = Dictionary(
                uniqueKeysWithValues: DemoStory.Collection.allCases.map {
                    (display == .laptop ? $0.laptopDesktop : $0.monitorDesktop, display.spaceID(for: $0))
                }
            )
        }
    }

    /// - Parameter items: The apps of the switcher. Those that are not running have no windows.
    static func snapshot(of items: [SwitcherItem]) -> SwitcherPlacementSnapshot {
        var knownWindows: [pid_t: SwitcherKnownWindows] = [:]
        var spaceIDs: [String: Set<SpaceID>] = [:]
        for item in items {
            guard let processID = item.application?.processIdentifier else {
                continue
            }
            let index = Int(processID - firstProcessID)
            var spacesByWindow: [WindowID: Set<SpaceID>] = [:]
            for (offset, window) in DemoStory.apps[index].windows.enumerated() {
                spacesByWindow[WindowID(1_000 + index * 10 + offset)] = [window.display.spaceID(for: window.collection)]
            }
            let allSpaces = Set(spacesByWindow.values.flatMap { $0 })
            knownWindows[processID] = SwitcherKnownWindows(
                ids: Set(spacesByWindow.keys),
                spaceIDs: allSpaces,
                spaceIDsByWindowID: spacesByWindow,
                isComplete: true
            )
            spaceIDs[item.dedupeKey] = allSpaces
        }
        return SwitcherPlacementSnapshot(
            id: UUID(),
            // Otherwise the app would look for newer windows after two seconds, and these apps have none.
            capturedAt: .distantFuture,
            knownWindowsByProcessID: knownWindows,
            spaceIDsByItemKey: spaceIDs,
            openWindowSpaceIDsByItemKey: spaceIDs,
            openWindowItemKeys: Set(spaceIDs.keys),
            targetSpaceIDsByConfigurationID: Dictionary(
                uniqueKeysWithValues: DemoStory.Collection.allCases.map { collection in
                    (collection.id, Set(DemoStory.Display.allCases.map { $0.spaceID(for: collection) }))
                }
            )
        )
    }
}
