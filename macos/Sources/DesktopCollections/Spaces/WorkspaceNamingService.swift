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
            return "M?"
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
            return "M? - \(display.name)"
        }
        return monitorLabel(
            forDisplayAt: index,
            includeSystemNameForCustom: includeSystemNameForCustom
        )
    }

    func desktopLabel(_ desktopNumber: Int) -> String {
        WorkspaceNameFormatter.desktopLabel(
            number: desktopNumber,
            customName: customDesktopName(for: desktopNumber)
        )
    }
}
