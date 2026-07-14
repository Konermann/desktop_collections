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
        let timeout = max(1.2, app.spacesAPI.missionControlWaitTime * 4)
        waitForConfiguration(
            plan.configuration,
            deadline: Date().addingTimeInterval(timeout)
        ) { [weak self] in
            guard let self else {
                completion(false)
                return
            }
            self.perform(plan, completion: completion)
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
        let focused = focusWindow(for: application, matching: windowIDs)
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
        configuration: DesktopConfiguration,
        urls: [URL],
        completion: @escaping (Bool) -> Void
    ) -> Bool {
        guard !application.isTerminated else {
            return false
        }

        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let existingWindowIDs = app.switcherCoordinator.placementService.knownWindowIDs(
            for: application,
            context: context
        )
        guard postNewWindowShortcut(to: application.processIdentifier) else {
            return false
        }

        let timeout = max(1.2, app.spacesAPI.missionControlWaitTime * 4)
        waitForNewWindow(
            for: application,
            browser: browser,
            configuration: configuration,
            excluding: existingWindowIDs,
            urls: urls,
            deadline: Date().addingTimeInterval(timeout),
            completion: completion
        )
        spacesetsDebugLog(
            "requested targeted browser window name=\(browser.reference.name) pid=\(application.processIdentifier) urls=\(urls.count)",
            category: "Links"
        )
        return true
    }

    private func perform(
        _ plan: CollectionBrowserSwitcherPlan,
        completion: @escaping (Bool) -> Void
    ) {
        switch plan.action {
        case .standardApplication:
            completion(false)
        case .reuseWindow:
            guard let application = plan.application else {
                completion(false)
                return
            }
            completion(
                focusExistingWindow(for: application, in: plan.configuration) ||
                    application.activate(options: [])
            )
        case .createWindow:
            guard let application = plan.application else {
                completion(launch(plan.browser))
                return
            }
            let requested = openNewWindow(
                with: plan.browser,
                application: application,
                configuration: plan.configuration,
                urls: [],
                completion: completion
            )
            if !requested {
                completion(false)
            }
        case .launchApplication:
            completion(launch(plan.browser))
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

    private func waitForNewWindow(
        for application: NSRunningApplication,
        browser: LinkBrowserResolution,
        configuration: DesktopConfiguration,
        excluding existingWindowIDs: Set<WindowID>,
        urls: [URL],
        deadline: Date,
        completion: @escaping (Bool) -> Void
    ) {
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let targetWindowIDs = app.switcherCoordinator.placementService.knownWindowIDs(
            for: application,
            in: configuration,
            context: context
        )
        let newWindowIDs = targetWindowIDs.subtracting(existingWindowIDs)
        if !newWindowIDs.isEmpty {
            let focused = focusWindow(for: application, matching: newWindowIDs)
            if focused {
                deliver(
                    urls,
                    toNewWindowOf: application
                ) { delivered in
                    spacesetsDebugLog(
                        "created collection browser window name=\(browser.reference.name) collection=\(configuration.name) windows=\(newWindowIDs.sorted()) delivered=\(delivered)",
                        category: "Links"
                    )
                    completion(delivered)
                }
                return
            }
        }

        guard Date() < deadline, !application.isTerminated else {
            spacesetsDebugLog(
                "targeted browser window did not appear name=\(browser.reference.name) collection=\(configuration.name)",
                category: "Links"
            )
            completion(false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval) { [weak self] in
            self?.waitForNewWindow(
                for: application,
                browser: browser,
                configuration: configuration,
                excluding: existingWindowIDs,
                urls: urls,
                deadline: deadline,
                completion: completion
            )
        }
    }

    private func focusWindow(
        for application: NSRunningApplication,
        matching windowIDs: Set<WindowID>
    ) -> Bool {
        windowFocusService.focusWindow(
            processID: application.processIdentifier,
            matching: windowIDs
        )
    }

    private func deliver(
        _ urls: [URL],
        toNewWindowOf application: NSRunningApplication,
        completion: @escaping (Bool) -> Void
    ) {
        guard let firstURL = urls.first else {
            completion(true)
            return
        }
        guard postURLInCurrentTab(firstURL, to: application.processIdentifier) else {
            completion(false)
            return
        }

        let remainingURLs = Array(urls.dropFirst())
        guard !remainingURLs.isEmpty else {
            completion(true)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self, application] in
            guard let self else {
                completion(false)
                return
            }
            completion(
                self.app.switcherCoordinator.activationService.openWebURLs(
                    remainingURLs,
                    in: application
                )
            )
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

    private func postNewWindowShortcut(to processID: pid_t) -> Bool {
        postKey(CGKeyCode(45), flags: .maskCommand, to: processID)
    }

    private func postURLInCurrentTab(_ url: URL, to processID: pid_t) -> Bool {
        guard postKey(CGKeyCode(37), flags: .maskCommand, to: processID),
              postText(url.absoluteString, to: processID) else {
            return false
        }
        return postKey(CGKeyCode(36), flags: [], to: processID)
    }

    private func postKey(
        _ keyCode: CGKeyCode,
        flags: CGEventFlags,
        to processID: pid_t
    ) -> Bool {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return false
        }
        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.postToPid(processID)
        keyUp.postToPid(processID)
        return true
    }

    private func postText(_ text: String, to processID: pid_t) -> Bool {
        let characters = Array(text.utf16)
        guard !characters.isEmpty,
              let event = CGEvent(
                  keyboardEventSource: CGEventSource(stateID: .combinedSessionState),
                  virtualKey: CGKeyCode(0),
                  keyDown: true
              ) else {
            return false
        }
        characters.withUnsafeBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else {
                return
            }
            event.keyboardSetUnicodeString(
                stringLength: buffer.count,
                unicodeString: baseAddress
            )
        }
        event.postToPid(processID)
        return true
    }
}
