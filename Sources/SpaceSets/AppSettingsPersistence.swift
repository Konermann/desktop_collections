import Foundation

extension AppCoordinator {
    func saveSettings() {
        settingsService.save()
    }
}
