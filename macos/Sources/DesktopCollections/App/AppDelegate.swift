import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let appCoordinator = AppCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        appCoordinator.applicationDidFinishLaunching()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if !flag {
            appCoordinator.showDesktopCollectionsWindow()
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        appCoordinator.incomingURLCoordinator.handle(urls)
    }

    func applicationWillTerminate(_ notification: Notification) {
        appCoordinator.applicationWillTerminate()
    }
}
