import Foundation

final class WorkspaceNamingService {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func customMonitorName(for displayID: String) -> String? {
        WorkspaceNameFormatter.normalizedName(app.settings.monitorNames?[displayID])
    }

    func displayName(_ display: DisplayInfo) -> String {
        customMonitorName(for: display.id) ?? display.name
    }

    func customDesktopName(for desktopNumber: Int) -> String? {
        WorkspaceNameFormatter.normalizedName(app.settings.desktopNames?[String(desktopNumber)])
    }

    func monitorLabel(
        forDisplayAt index: Int,
        includeSystemNameForCustom: Bool = false
    ) -> String {
        guard app.displays.indices.contains(index) else {
            return "Unknown display"
        }
        let display = app.displays[index]
        return WorkspaceNameFormatter.monitorLabel(
            index: index,
            systemName: display.name,
            customName: customMonitorName(for: display.id),
            includeSystemNameForCustom: includeSystemNameForCustom
        )
    }

    func monitorLabel(
        for display: DisplayInfo,
        includeSystemNameForCustom: Bool = false
    ) -> String {
        guard let index = app.displays.firstIndex(where: { $0.id == display.id }) else {
            return display.name
        }
        return monitorLabel(
            forDisplayAt: index,
            includeSystemNameForCustom: includeSystemNameForCustom
        )
    }

    /// The desktops that a collection uses on the connected displays, for example "Desktops 1 and 4".
    func desktops(of configuration: DesktopConfiguration) -> String {
        let shown = app.displays.compactMap { configuration.assignments[$0.id] }
        return desktops(Set(shown.isEmpty ? Array(configuration.assignments.values) : shown).sorted())
    }

    func desktops(_ numbers: [Int]) -> String {
        WorkspaceNameFormatter.desktops(numbers, names: app.settings.desktopNames ?? [:])
    }
}
