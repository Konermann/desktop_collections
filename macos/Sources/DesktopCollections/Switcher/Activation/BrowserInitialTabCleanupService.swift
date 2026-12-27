import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation

final class BrowserInitialTabCleanupService {
    struct CleanupSession {
        var processID: pid_t
        var windowIDs: Set<WindowID>
        var initialTabTitle: String?
        var enabledEnhancedUIForSession: Bool
    }

    private struct InspectedTab {
        var descriptor: BrowserTabDescriptor
        var element: AXUIElement
        var closeButton: AXUIElement?
    }

    private static let enhancedUserInterfaceAttribute = "AXEnhancedUserInterface"

    /// Prepares a new browser window for the cleanup right before it gets a link: remembers the title of its only tab
    /// and makes Firefox show its tabs to other apps.
    func beginCleanupSession(
        for application: NSRunningApplication,
        windowIDs: Set<WindowID>
    ) -> CleanupSession {
        let processID = application.processIdentifier
        guard AXIsProcessTrusted(), !windowIDs.isEmpty else {
            return CleanupSession(
                processID: processID,
                windowIDs: windowIDs,
                initialTabTitle: nil,
                enabledEnhancedUIForSession: false
            )
        }

        // Other browsers always show their tabs, and would start to describe whole pages.
        let enabledEnhancedUI = Self.isFirefox(application) &&
            enableEnhancedAccessibilityIfNeeded(processID: processID)
        let initialTabTitle = captureInitialTabTitle(processID: processID, windowIDs: windowIDs)
        return CleanupSession(
            processID: processID,
            windowIDs: windowIDs,
            initialTabTitle: initialTabTitle,
            enabledEnhancedUIForSession: enabledEnhancedUI
        )
    }

    /// Closes the untouched initial empty tab on a newly created browser window once the
    /// delivered link tab appears. Always restores `AXEnhancedUserInterface` if we enabled it.
    func closeInitialBlankTabIfNeeded(
        for application: NSRunningApplication,
        session: CleanupSession,
        deliveredURLs: [URL],
        completion: @escaping () -> Void
    ) {
        let finish: () -> Void = { [weak self] in
            if session.enabledEnhancedUIForSession {
                self?.restoreEnhancedAccessibility(processID: session.processID)
            }
            completion()
        }

        guard AXIsProcessTrusted(),
              !application.isTerminated,
              !session.windowIDs.isEmpty,
              !deliveredURLs.isEmpty else {
            finish()
            return
        }

        let startTime = Date()
        let deadline = startTime.addingTimeInterval(BrowserInitialTabCleanupPolicy.cleanupTimeout)
        pollAndClose(
            application: application,
            session: session,
            deliveredURLs: deliveredURLs,
            lastObservedTabs: [],
            startTime: startTime,
            deadline: deadline,
            finish: finish
        )
    }

    private func captureInitialTabTitle(
        processID: pid_t,
        windowIDs: Set<WindowID>
    ) -> String? {
        guard let window = matchingWindowElement(processID: processID, windowIDs: windowIDs) else {
            return nil
        }
        let tabs = inspectTabs(in: window)
        // Safari has no tab bar as long as there is only one tab. The window then has the title of the tab.
        return tabs.isEmpty ? window.string(kAXTitleAttribute) : tabs.count == 1 ? tabs[0].descriptor.title : nil
    }

    /// Whether the browser is Firefox or based on it.
    private static func isFirefox(_ application: NSRunningApplication) -> Bool {
        guard let programs = application.executableURL?.deletingLastPathComponent() else {
            return false
        }
        return FileManager.default.fileExists(atPath: programs.appendingPathComponent("XUL").path)
    }

    private func pollAndClose(
        application: NSRunningApplication,
        session: CleanupSession,
        deliveredURLs: [URL],
        lastObservedTabs: [BrowserTabDescriptor],
        startTime: Date,
        deadline: Date,
        finish: @escaping () -> Void
    ) {
        guard !application.isTerminated else {
            finish()
            return
        }

        let pid = application.processIdentifier
        var observedTabs = lastObservedTabs
        if let window = matchingWindowElement(processID: pid, windowIDs: session.windowIDs) {
            let tabs = inspectTabs(in: window)
            observedTabs = tabs.map(\.descriptor)
            let decision = BrowserInitialTabCleanupPolicy.decision(
                tabs: observedTabs,
                initialTabTitle: session.initialTabTitle,
                deliveredURLs: deliveredURLs
            )
            switch decision {
            case let .closeTab(index, isSelected, viaCloseButton):
                guard tabs.indices.contains(index) else {
                    finish()
                    return
                }
                let target = tabs[index]
                let method = closeTab(
                    target,
                    in: application,
                    window: window,
                    isSelected: isSelected,
                    preferDirectCloseButton: viaCloseButton
                )
                let elapsedMs = Int(Date().timeIntervalSince(startTime) * 1000)
                desktopCollectionsDebugLog(
                    "initial blank tab cleanup pid=\(pid) windows=\(session.windowIDs.sorted()) tabs=\(tabs.count) firstSelected=\(isSelected) method=\(method ?? "none") enhancedUI=\(session.enabledEnhancedUIForSession) elapsedMs=\(elapsedMs)",
                    category: "CollectionWindows"
                )
                finish()
                return
            case .keepAllTabs:
                let elapsedMs = Int(Date().timeIntervalSince(startTime) * 1000)
                desktopCollectionsDebugLog(
                    "initial blank tab cleanup kept tabs pid=\(pid) tabs=\(observedTabs.count) enhancedUI=\(session.enabledEnhancedUIForSession) elapsedMs=\(elapsedMs)",
                    category: "CollectionWindows"
                )
                finish()
                return
            case .waitForDeliveredTab:
                break
            }
        }

        guard Date() < deadline else {
            let elapsedMs = Int(Date().timeIntervalSince(startTime) * 1000)
            desktopCollectionsDebugLog(
                "initial blank tab cleanup timed out pid=\(pid) windows=\(session.windowIDs.sorted()) tabs=\(observedTabs.count) firstSelected=\(observedTabs.first?.isSelected ?? false) enhancedUI=\(session.enabledEnhancedUIForSession) elapsedMs=\(elapsedMs)",
                category: "CollectionWindows"
            )
            finish()
            return
        }
        DispatchQueue.main.asyncAfter(
            deadline: .now() + BrowserInitialTabCleanupPolicy.cleanupPollInterval
        ) { [weak self, application] in
            self?.pollAndClose(
                application: application,
                session: session,
                deliveredURLs: deliveredURLs,
                lastObservedTabs: observedTabs,
                startTime: startTime,
                deadline: deadline,
                finish: finish
            )
        }
    }

    private func closeTab(
        _ tab: InspectedTab,
        in application: NSRunningApplication,
        window: AXUIElement,
        isSelected: Bool,
        preferDirectCloseButton: Bool
    ) -> String? {
        if preferDirectCloseButton,
           let closeButton = tab.closeButton,
           closeButton.perform(kAXPressAction) {
            return "closeButton"
        }

        if supportedActions(of: tab.element).contains("AXClose"),
           tab.element.perform("AXClose") {
            return "axCloseAction"
        }

        // If Tab 0 is already selected (e.g. Firefox opened the link in a background tab),
        // File -> Close Tab (Cmd+W) closes Tab 0 directly and focuses the link tab.
        if isSelected,
           closeSelectedTabFromMenu(of: application, in: window) {
            return "selectedMenuCloseTab"
        }

        // Otherwise select Tab 0 (already verified >= 2 tabs and blank), then press its
        // revealed close button or File -> Close Tab.
        guard tab.element.perform(kAXPressAction) else {
            return nil
        }
        if let revealedCloseButton = findCloseButton(in: tab.element),
           revealedCloseButton.perform(kAXPressAction) {
            return "selectThenCloseButton"
        }

        let refreshedTabs = inspectTabs(in: window)
        guard refreshedTabs.count >= 2,
              refreshedTabs[0].descriptor.isSelected,
              refreshedTabs[0].descriptor.title == tab.descriptor.title else {
            return nil
        }
        if closeSelectedTabFromMenu(of: application, in: window) {
            return "selectThenMenuCloseTab"
        }
        return nil
    }

    private func enableEnhancedAccessibilityIfNeeded(processID: pid_t) -> Bool {
        let axApp = AXUIElementCreateApplication(processID)
        let attribute = Self.enhancedUserInterfaceAttribute as CFString
        var value: CFTypeRef?
        // Without an answer it could be on already, for VoiceOver, and must not be turned off later.
        guard AXUIElementCopyAttributeValue(axApp, attribute, &value) != .cannotComplete,
              (value as? NSNumber)?.boolValue != true else {
            return false
        }
        // A busy browser answers too late but still turns it on.
        let result = AXUIElementSetAttributeValue(axApp, attribute, kCFBooleanTrue)
        return result == .success || result == .cannotComplete
    }

    private func restoreEnhancedAccessibility(processID: pid_t) {
        AXUIElementCreateApplication(processID).set(Self.enhancedUserInterfaceAttribute, to: kCFBooleanFalse)
    }

    private func matchingWindowElement(
        processID: pid_t,
        windowIDs: Set<WindowID>
    ) -> AXUIElement? {
        AXUIElementCreateApplication(processID).elements(kAXWindowsAttribute)?.first { window in
            window.windowID.map(windowIDs.contains) == true
        }
    }

    private func inspectTabs(in window: AXUIElement) -> [InspectedTab] {
        var queue: [(element: AXUIElement, depth: Int)] = [(window, 0)]
        var visitedCount = 0
        var fallbackTabButtons: [AXUIElement] = []

        while !queue.isEmpty && visitedCount < 160 {
            let current = queue.removeFirst()
            visitedCount += 1

            let role = current.element.string(kAXRoleAttribute)
            if role == "AXWebArea" ||
                role == kAXMenuBarRole ||
                role == kAXTextFieldRole ||
                role == kAXComboBoxRole ||
                role == kAXStaticTextRole ||
                role == kAXImageRole {
                continue
            }

            if role == kAXTabGroupRole {
                let selectedChildren = current.element.elements(kAXSelectedChildrenAttribute) ?? []
                let tabElements = extractTabElements(fromTabGroup: current.element)
                if !tabElements.isEmpty {
                    return buildInspectedTabs(
                        from: tabElements,
                        selectedChildren: selectedChildren
                    )
                }
            }

            if current.element.string(kAXSubroleAttribute) == "AXTabButton" {
                fallbackTabButtons.append(current.element)
                continue
            }

            guard current.depth < 6,
                  let childElements = current.element.elements(kAXChildrenAttribute) else {
                continue
            }
            for child in childElements {
                queue.append((child, current.depth + 1))
            }
        }

        guard !fallbackTabButtons.isEmpty else {
            return []
        }
        return buildInspectedTabs(from: fallbackTabButtons, selectedChildren: [])
    }

    private func extractTabElements(fromTabGroup tabGroup: AXUIElement) -> [AXUIElement] {
        if let tabs = tabGroup.elements(kAXTabsAttribute), !tabs.isEmpty {
            return tabs
        }
        guard let children = tabGroup.elements(kAXChildrenAttribute) else {
            return []
        }
        return children.filter { element in
            let role = element.string(kAXRoleAttribute)
            let subrole = element.string(kAXSubroleAttribute)
            return subrole == "AXTabButton" || role == kAXRadioButtonRole
        }
    }

    private func buildInspectedTabs(
        from elements: [AXUIElement],
        selectedChildren: [AXUIElement]
    ) -> [InspectedTab] {
        elements.enumerated().map { index, element in
            let title = element.string(kAXTitleAttribute) ??
                element.string(kAXDescriptionAttribute) ??
                ""
            let selectedAttr = element.boolean(kAXSelectedAttribute) == true
            let valueSelected = element.integer(kAXValueAttribute) == 1
            let inSelectedChildren = selectedChildren.contains { CFEqual($0, element) }
            let closeButton = findCloseButton(in: element)
            return InspectedTab(
                descriptor: BrowserTabDescriptor(
                    index: index,
                    title: title,
                    isSelected: selectedAttr || valueSelected || inSelectedChildren,
                    hasCloseButton: closeButton != nil
                ),
                element: element,
                closeButton: closeButton
            )
        }
    }

    private func findCloseButton(in tabElement: AXUIElement) -> AXUIElement? {
        var queue: [(element: AXUIElement, depth: Int)] = [(tabElement, 0)]
        var buttons: [AXUIElement] = []
        var visited = 0

        while !queue.isEmpty && visited < 16 {
            let current = queue.removeFirst()
            visited += 1

            if current.depth > 0,
               current.element.string(kAXRoleAttribute) == kAXButtonRole {
                buttons.append(current.element)
                continue
            }
            guard current.depth < 3,
                  let children = current.element.elements(kAXChildrenAttribute) else {
                continue
            }
            for child in children {
                queue.append((child, current.depth + 1))
            }
        }

        let isOnlyButton = buttons.count == 1
        return buttons.first { button in
            BrowserInitialTabCleanupPolicy.isCloseTabButton(
                title: button.string(kAXTitleAttribute),
                description: button.string(kAXDescriptionAttribute),
                subrole: button.string(kAXSubroleAttribute),
                isOnlyButtonInTab: isOnlyButton
            )
        }
    }

    private func closeSelectedTabFromMenu(of application: NSRunningApplication, in window: AXUIElement) -> Bool {
        let axApp = AXUIElementCreateApplication(application.processIdentifier)
        // The menu acts on the focused window, which may be another one by now.
        guard let focusedWindow = axApp.element(kAXFocusedWindowAttribute),
              CFEqual(focusedWindow, window),
              let menuBar = axApp.element(kAXMenuBarAttribute),
              let topItems = menuBar.elements(kAXChildrenAttribute),
              topItems.count > 1 else {
            return false
        }
        let withoutApple = Array(topItems.dropFirst())
        let ordered = withoutApple.count > 1
            ? [withoutApple[1], withoutApple[0]] + Array(withoutApple.dropFirst(2))
            : withoutApple

        for topItem in ordered {
            guard let submenus = topItem.elements(kAXChildrenAttribute) else {
                continue
            }
            for submenu in submenus {
                guard let items = submenu.elements(kAXChildrenAttribute) else {
                    continue
                }
                if let match = items.first(where: { item in
                    BrowserInitialTabCleanupPolicy.isCloseTabMenuItem(
                        title: item.string(kAXTitleAttribute),
                        commandChar: item.string(kAXMenuItemCmdCharAttribute),
                        commandModifiers: item.integer(kAXMenuItemCmdModifiersAttribute),
                        enabled: item.boolean(kAXEnabledAttribute)
                    )
                }) {
                    return match.perform(kAXPressAction)
                }
            }
        }
        return false
    }

    private func supportedActions(of element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success,
              let list = names as? [String] else {
            return []
        }
        return list
    }
}
