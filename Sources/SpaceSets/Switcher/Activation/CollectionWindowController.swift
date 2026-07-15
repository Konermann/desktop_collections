import AppKit
import CoreGraphics
import Foundation

struct CollectionWindowSwitcherPlan {
    var action: CollectionWindowAction
    var appID: String
    var appName: String
    var launchURL: URL?
    var configuration: DesktopConfiguration
    var application: NSRunningApplication?
}

struct CollectionVisibleWindowFocusResult {
    var hasVisibleWindow: Bool?
    var didFocus: Bool
}

final class CollectionWindowController {
    private static let newWindowKeyCode = CGKeyCode(45)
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
    ) -> CollectionWindowSwitcherPlan? {
        guard usesWindowPerCollectionBehavior(item) else {
            return nil
        }

        let presence = application.map {
            windowPresence(for: $0, in: configuration)
        } ?? .absent
        let hasVisibleWindow = application.map {
            app.switcherCoordinator.activationService.applicationHasVisibleNormalWindow($0)
        } ?? false
        let action = CollectionWindowPolicy.action(
            isEnabled: true,
            hasRunningApplication: application != nil,
            windowPresence: presence,
            hasVisibleWindow: hasVisibleWindow
        )
        return CollectionWindowSwitcherPlan(
            action: action,
            appID: item.id,
            appName: item.name,
            launchURL: item.launchURL,
            configuration: configuration,
            application: application
        )
    }

    func usesWindowPerCollectionBehavior(_ item: SwitcherItem) -> Bool {
        usesWindowPerCollectionBehavior(id: item.id, launchURL: item.launchURL)
    }

    func usesWindowPerCollectionBehavior(id: String, launchURL: URL?) -> Bool {
        let configuredEntries = app.settings.switcherWindowPerCollectionApps ?? []
        if configuredEntries.contains(where: { $0.id == id }) {
            return true
        }
        guard let launchPath = launchURL?.standardizedFileURL.path else {
            return false
        }
        return configuredEntries.contains { entry in
            app.switcherCoordinator.appIdentityLookupController.switcherLaunchURL(for: entry)?
                .standardizedFileURL.path == launchPath
        }
    }

    func performSwitcherPlan(
        _ plan: CollectionWindowSwitcherPlan,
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
                "focused collection app window collection=\(configuration.name) pid=\(application.processIdentifier) windows=\(windowIDs.sorted())",
                category: "CollectionWindows"
            )
        }
        return focused
    }

    func focusPreferredVisibleWindow(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration
    ) -> CollectionVisibleWindowFocusResult {
        guard let visibleWindowIDs = app.switcherCoordinator.activationService
            .visibleNormalWindowIDs(application) else {
            return CollectionVisibleWindowFocusResult(hasVisibleWindow: nil, didFocus: false)
        }
        guard !visibleWindowIDs.isEmpty else {
            return CollectionVisibleWindowFocusResult(hasVisibleWindow: false, didFocus: false)
        }

        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let collectionWindowIDs = app.switcherCoordinator.placementService.knownWindowIDs(
            for: application,
            in: configuration,
            context: context
        )
        let preferredWindowIDs = CollectionWindowPolicy.preferredVisibleWindowIDs(
            visibleWindowIDs: visibleWindowIDs,
            collectionWindowIDs: collectionWindowIDs
        )
        let focused = focusWindow(for: application, matching: preferredWindowIDs)
        spacesetsDebugLog(
            "visible collection window selection collection=\(configuration.name) pid=\(application.processIdentifier) visible=\(visibleWindowIDs.sorted()) collectionMatches=\(collectionWindowIDs.sorted()) preferred=\(preferredWindowIDs.sorted()) focused=\(focused)",
            category: "CollectionWindows"
        )
        return CollectionVisibleWindowFocusResult(hasVisibleWindow: true, didFocus: focused)
    }

    @discardableResult
    func openNewWindow(
        appName: String,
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
        guard postNewWindowShortcut(for: application, appName: appName) else {
            return false
        }

        let timeout = max(1.2, app.spacesAPI.missionControlWaitTime * 4)
        waitForNewWindow(
            for: application,
            appName: appName,
            configuration: configuration,
            excluding: existingWindowIDs,
            urls: urls,
            deadline: Date().addingTimeInterval(timeout),
            completion: completion
        )
        spacesetsDebugLog(
            "requested targeted app window name=\(appName) pid=\(application.processIdentifier) urls=\(urls.count)",
            category: "CollectionWindows"
        )
        return true
    }

    private func perform(
        _ plan: CollectionWindowSwitcherPlan,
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
                completion(launch(plan))
                return
            }
            let requested = openNewWindow(
                appName: plan.appName,
                application: application,
                configuration: plan.configuration,
                urls: [],
                completion: completion
            )
            if !requested {
                completion(false)
            }
        case .launchApplication:
            completion(launch(plan))
        }
    }

    private func launch(_ plan: CollectionWindowSwitcherPlan) -> Bool {
        guard let launchURL = plan.launchURL else {
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = app.switcherCoordinator
            .appIdentityLookupController.switcherIdentityQuery(forStoredID: plan.appID)
            .requiresExactApplicationInstance
        configuration.allowsRunningApplicationSubstitution = false
        NSWorkspace.shared.openApplication(
            at: launchURL,
            configuration: configuration
        ) { [weak self] _, error in
            guard let error else {
                return
            }
            DispatchQueue.main.async {
                self?.app.setStatus(
                    "Could not launch \(plan.appName): \(error.localizedDescription)",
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
        appName: String,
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
                        "created collection app window name=\(appName) collection=\(configuration.name) windows=\(newWindowIDs.sorted()) delivered=\(delivered)",
                        category: "CollectionWindows"
                    )
                    completion(delivered)
                }
                return
            }
        }

        guard Date() < deadline, !application.isTerminated else {
            spacesetsDebugLog(
                "targeted app window did not appear name=\(appName) collection=\(configuration.name)",
                category: "CollectionWindows"
            )
            completion(false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval) { [weak self] in
            self?.waitForNewWindow(
                for: application,
                appName: appName,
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

    private func postNewWindowShortcut(
        for application: NSRunningApplication,
        appName: String
    ) -> Bool {
        let shortcut = CollectionWindowPolicy.newWindowShortcut(
            bundleIdentifier: application.bundleIdentifier,
            appName: appName
        )
        let flags: CGEventFlags = shortcut == .commandShiftN ?
            [.maskCommand, .maskShift] : .maskCommand
        return postKey(Self.newWindowKeyCode, flags: flags, to: application.processIdentifier)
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
