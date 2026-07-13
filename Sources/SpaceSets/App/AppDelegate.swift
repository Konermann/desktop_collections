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

    func application(_ application: NSApplication, open urls: [URL]) {
        appCoordinator.linkRoutingController.handle(urls)
    }

    func applicationWillTerminate(_ notification: Notification) {
        appCoordinator.applicationWillTerminate()
    }
}
