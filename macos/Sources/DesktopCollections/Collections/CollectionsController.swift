import AppKit

/// The displays and the current collection.
final class CollectionsController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func reloadDisplays(refreshSpaceCache: Bool = true) {
        app.spaceService.reloadDisplays()
        if refreshSpaceCache {
            app.refreshDesktopSpaceCache()
        }
    }

    var selectedConfigurationIndex: Int? {
        app.settings.configurations.firstIndex { $0.id == app.settings.selectedConfigurationID }
    }

    var selectedConfiguration: DesktopConfiguration? {
        selectedConfigurationIndex.map { app.settings.configurations[$0] }
    }

    /// Ends the editing of a field in the settings, which saves it.
    func commitEditing() {
        app.window?.makeFirstResponder(nil)
    }

    func desktopSummary(for configuration: DesktopConfiguration) -> String {
        app.displays
            .compactMap { configuration.assignments[$0.id] }
            .map(app.workspaceNaming.desktopLabel)
            .joined(separator: "+")
    }
}
