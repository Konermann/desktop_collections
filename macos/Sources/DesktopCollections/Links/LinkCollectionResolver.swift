import Foundation

/// Finds the collection that a link belongs to: the one the user looks at. After a swipe or a click in
/// Mission Control, that is not the one chosen last in this app.
final class LinkCollectionResolver {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func visibleCollection() -> DesktopConfiguration? {
        // macOS does not say when the user adds, removes or moves a desktop in Mission Control.
        app.updateDesktopSpaceMap()
        return Self.collection(
            in: app.settings.configurations,
            selectedID: app.settings.selectedConfigurationID,
            visibleDesktops: app.spaceService.visibleDesktopNumbers(),
            focusedDisplayID: app.spaceService.focusedDisplayID()
        )
    }

    /// Whether a display shows a desktop that belongs to other collections only.
    func showsOtherCollection(than configuration: DesktopConfiguration) -> Bool {
        Self.showsOtherCollection(
            than: configuration,
            in: app.settings.configurations,
            visibleDesktops: app.spaceService.visibleDesktopNumbers()
        )
    }

    static func showsOtherCollection(
        than configuration: DesktopConfiguration,
        in configurations: [DesktopConfiguration],
        visibleDesktops: [String: Int]
    ) -> Bool {
        visibleDesktops.contains { displayID, desktop in
            configuration.assignments[displayID] != desktop &&
                configurations.contains { $0.assignments[displayID] == desktop }
        }
    }

    /// - Parameter visibleDesktops: The number of the desktop on each display.
    /// - Returns: The selected collection if nothing speaks for another one.
    static func collection(
        in configurations: [DesktopConfiguration],
        selectedID: UUID?,
        visibleDesktops: [String: Int],
        focusedDisplayID: String?
    ) -> DesktopConfiguration? {
        let selected = configurations.first { $0.id == selectedID }
        guard let focusedDisplayID, let desktop = visibleDesktops[focusedDisplayID] else {
            return selected
        }
        let candidates = configurations.filter { $0.assignments[focusedDisplayID] == desktop }
        if let selected, candidates.contains(selected) {
            return selected
        }
        func matchingDisplays(_ configuration: DesktopConfiguration) -> Int {
            visibleDesktops.filter { configuration.assignments[$0.key] == $0.value }.count
        }
        return candidates.max { matchingDisplays($0) < matchingDisplays($1) } ?? selected
    }
}
