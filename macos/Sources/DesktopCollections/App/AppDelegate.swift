import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let appCoordinator = AppCoordinator()
    private let terminationSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The installer ends the app this way. By default it would stop before saving.
        signal(SIGTERM, SIG_IGN)
        terminationSignal.setEventHandler { NSApp.terminate(nil) }
        terminationSignal.resume()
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

    /// Handoff from an iPhone or iPad, which macOS offers to the default browser.
    func application(
        _ application: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb, let url = userActivity.webpageURL else {
            return false
        }
        appCoordinator.incomingURLCoordinator.handle([url])
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        appCoordinator.applicationWillTerminate()
    }
}
