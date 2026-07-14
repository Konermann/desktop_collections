import AppKit
import CoreGraphics
import Foundation

struct CollectionBrowserSwitcherPlan {
    var action: CollectionBrowserWindowAction
    var browser: LinkBrowserResolution
    var configuration: DesktopConfiguration
    var application: NSRunningApplication?
}

final class CollectionBrowserWindowController {
    private unowned let app: AppCoordinator
    private let windowFocusService = ApplicationWindowFocusService()
    private let pollInterval: TimeInterval = 0.04

    init(app: AppCoordinator) {
        self.app = app
    }

    func switcherPlan(
        for item: SwitcherItem,
        application: NSRunningApplication?,
        configuration: DesktopConfiguration
    ) -> CollectionBrowserSwitcherPlan? {
        guard configuration.effectiveBrowserOpeningMode == .collectionWindows,
              let browser = app.linkRoutingController.resolver.preferredBrowser(for: configuration),
              represents(item: item, application: application, browser: browser) else {
            return nil
        }

        let presence = application.map {
            windowPresence(for: $0, in: configuration)
        } ?? .absent
        let hasVisibleWindow = application.map {
            app.switcherCoordinator.activationService.applicationHasVisibleNormalWindow($0)
        } ?? false
        let action = CollectionBrowserWindowPolicy.action(
            mode: configuration.effectiveBrowserOpeningMode,
            hasRunningApplication: application != nil,
            windowPresence: presence,
            hasVisibleWindow: hasVisibleWindow
        )
        return CollectionBrowserSwitcherPlan(
            action: action,
            browser: browser,
            configuration: configuration,
            application: application
        )
    }

    func performSwitcherPlan(
        _ plan: CollectionBrowserSwitcherPlan,
        completion: @escaping (Bool) -> Void
    ) {
        let timeout = max(0.8, app.spacesAPI.missionControlWaitTime * 3)
        waitForConfiguration(
            plan.configuration,
            deadline: Date().addingTimeInterval(timeout)
        ) { [weak self] in
            guard let self else {
                completion(false)
                return
            }
            completion(self.perform(plan))
        }
    }

    func windowPresence(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration
    ) -> SwitcherCollectionWindowPresence {
        app.switcherCoordinator.placementController.switcherWindowPresence(
            for: application,
            in: configuration
        )
    }

    func focusExistingWindow(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration
    ) -> Bool {
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let windowIDs = app.switcherCoordinator.placementService.knownWindowIDs(
            for: application,
            in: configuration,
            context: context
        )
        if application.isHidden {
            _ = application.unhide()
        }
        let focused = windowFocusService.focusWindow(
            processID: application.processIdentifier,
            matching: windowIDs
        )
        if focused {
            spacesetsDebugLog(
                "focused collection browser window name=\(configuration.name) pid=\(application.processIdentifier) windows=\(windowIDs.sorted())",
                category: "Links"
            )
        }
        return focused
    }

    @discardableResult
    func openNewWindow(
        with browser: LinkBrowserResolution,
        application: NSRunningApplication,
        urls: [URL]
    ) -> Bool {
        guard !application.isTerminated else {
            return false
        }

        if !urls.isEmpty,
           !isParallShortcut(browser.launchURL),
           let arguments = CollectionBrowserWindowPolicy.newWindowArguments(
               family: browser.family,
               urls: urls
           ),
           runBrowserCommand(at: browser.launchURL, arguments: arguments) {
            spacesetsDebugLog(
                "requested direct browser window name=\(browser.reference.name) urls=\(urls.count)",
                category: "Links"
            )
            return true
        }

        if application.isHidden {
            _ = application.unhide()
        }
        guard application.activate(options: []) else {
            return false
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self, application] in
            guard let self else {
                return
            }
            self.postNewWindowShortcut()
            guard !urls.isEmpty else {
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self, application] in
                _ = self?.app.switcherCoordinator.activationService.openWebURLs(urls, in: application)
            }
        }
        spacesetsDebugLog(
            "requested browser window with Command+N name=\(browser.reference.name) urls=\(urls.count)",
            category: "Links"
        )
        return true
    }

    private func perform(_ plan: CollectionBrowserSwitcherPlan) -> Bool {
        switch plan.action {
        case .standardApplication:
            return false
        case .reuseWindow:
            guard let application = plan.application else {
                return false
            }
            return focusExistingWindow(for: application, in: plan.configuration) ||
                application.activate(options: [])
        case .createWindow:
            guard let application = plan.application else {
                return launch(plan.browser)
            }
            return openNewWindow(with: plan.browser, application: application, urls: [])
        case .launchApplication:
            return launch(plan.browser)
        }
    }

    private func launch(_ browser: LinkBrowserResolution) -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        configuration.allowsRunningApplicationSubstitution = false
        NSWorkspace.shared.openApplication(
            at: browser.launchURL,
            configuration: configuration
        ) { [weak self] _, error in
            guard let error else {
                return
            }
            DispatchQueue.main.async {
                self?.app.setStatus(
                    "Could not launch \(browser.reference.name): \(error.localizedDescription)",
                    isError: true
                )
            }
        }
        return true
    }

    private func waitForConfiguration(
        _ configuration: DesktopConfiguration,
        deadline: Date,
        completion: @escaping () -> Void
    ) {
        if isConfigurationActive(configuration) || Date() >= deadline {
            completion()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval) { [weak self] in
            self?.waitForConfiguration(configuration, deadline: deadline, completion: completion)
        }
    }

    private func isConfigurationActive(_ configuration: DesktopConfiguration) -> Bool {
        guard let activeSpaces = try? app.spacesAPI.activeSpaces() else {
            return false
        }
        return app.displays.allSatisfy { display in
            guard let desktopNumber = configuration.assignments[display.id],
                  let expectedSpaceID = app.desktopSpaceIDByDisplayID[display.id]?[desktopNumber],
                  let managedDisplayID = app.managedDisplayIDByDisplayID[display.id] else {
                return false
            }
            return activeSpaces[managedDisplayID] == expectedSpaceID
        }
    }

    private func represents(
        item: SwitcherItem,
        application: NSRunningApplication?,
        browser: LinkBrowserResolution
    ) -> Bool {
        let itemURL = item.launchURL ?? application?.bundleURL
        if let itemURL {
            return itemURL.standardizedFileURL.path == browser.launchURL.standardizedFileURL.path
        }
        return item.id.caseInsensitiveCompare(browser.reference.id) == .orderedSame
    }

    private func isParallShortcut(_ applicationURL: URL) -> Bool {
        let path = applicationURL.standardizedFileURL.path
        return app.switcherCoordinator.appIdentityCacheController.parallShortcutApps().contains {
            $0.bundlePath == path
        }
    }

    private func runBrowserCommand(at applicationURL: URL, arguments: [String]) -> Bool {
        guard let executableURL = Bundle(url: applicationURL)?.executableURL else {
            return false
        }
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            return true
        } catch {
            spacesetsDebugLog(
                "direct browser window command failed path=\(applicationURL.path) error=\(error.localizedDescription)",
                category: "Links"
            )
            return false
        }
    }

    private func postNewWindowShortcut() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyCode = CGKeyCode(45)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
