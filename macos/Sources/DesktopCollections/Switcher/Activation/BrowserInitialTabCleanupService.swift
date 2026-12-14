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

    private typealias AXUIElementGetWindowFunction = @convention(c) (
        AXUIElement,
        UnsafeMutablePointer<CGWindowID>
    ) -> AXError

    private static let enhancedUserInterfaceAttribute = "AXEnhancedUserInterface" as CFString
    private let getWindowID: AXUIElementGetWindowFunction?

    init() {
        let processHandle = UnsafeMutableRawPointer(bitPattern: -2)
        getWindowID = dlsym(processHandle, "_AXUIElementGetWindow").map {
            unsafeBitCast($0, to: AXUIElementGetWindowFunction.self)
        }
    }

    /// Prepares a brand-new browser window for blank-tab cleanup right before URL delivery:
    /// enables `AXEnhancedUserInterface` if needed (required for Firefox/Gecko to expose
    /// `AXTabGroup`/`AXTabs`) and captures the single initial tab title if already populated.
    func beginCleanupSession(
        processID: pid_t,
        windowIDs: Set<WindowID>
    ) -> CleanupSession {
        guard AXIsProcessTrusted(), !windowIDs.isEmpty else {
            return CleanupSession(
                processID: processID,
                windowIDs: windowIDs,
                initialTabTitle: nil,
                enabledEnhancedUIForSession: false
            )
        }

        let enabledEnhancedUI = enableEnhancedAccessibilityIfNeeded(processID: processID)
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
        guard tabs.count == 1 else {
            return nil
        }
        return tabs[0].descriptor.title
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
                    "initial blank tab cleanup pid=\(pid) windows=\(session.windowIDs.sorted()) tabs=\(tabs.count) firstSelected=\(isSelected) title=\"\(target.descriptor.title)\" method=\(method ?? "none") enhancedUI=\(session.enabledEnhancedUIForSession) elapsedMs=\(elapsedMs)",
                    category: "CollectionWindows"
                )
                finish()
                return
            case .keepAllTabs:
                let elapsedMs = Int(Date().timeIntervalSince(startTime) * 1000)
                desktopCollectionsDebugLog(
                    "initial blank tab cleanup kept tabs pid=\(pid) tabs=\(observedTabs.count) firstTitle=\"\(observedTabs.first?.title ?? "")\" enhancedUI=\(session.enabledEnhancedUIForSession) elapsedMs=\(elapsedMs)",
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
                "initial blank tab cleanup timed out pid=\(pid) windows=\(session.windowIDs.sorted()) tabs=\(observedTabs.count) firstTitle=\"\(observedTabs.first?.title ?? "")\" firstSelected=\(observedTabs.first?.isSelected ?? false) enhancedUI=\(session.enabledEnhancedUIForSession) elapsedMs=\(elapsedMs)",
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
           AXUIElementPerformAction(closeButton, kAXPressAction as CFString) == .success {
            return "closeButton"
        }

        if supportedActions(of: tab.element).contains("AXClose"),
           AXUIElementPerformAction(tab.element, "AXClose" as CFString) == .success {
            return "axCloseAction"
        }

        // If Tab 0 is already selected (e.g. Firefox opened the link in a background tab),
        // File -> Close Tab (Cmd+W) closes Tab 0 directly and focuses the link tab.
        if isSelected,
           triggerCloseTabViaMenuBar(processID: application.processIdentifier) {
            return "selectedMenuCloseTab"
        }

        // Otherwise select Tab 0 (already verified >= 2 tabs and blank), then press its
        // revealed close button or File -> Close Tab.
        guard AXUIElementPerformAction(tab.element, kAXPressAction as CFString) == .success else {
            return nil
        }
        if let revealedCloseButton = findCloseButton(in: tab.element),
           AXUIElementPerformAction(revealedCloseButton, kAXPressAction as CFString) == .success {
            return "selectThenCloseButton"
        }

        let refreshedTabs = inspectTabs(in: window)
        guard refreshedTabs.count >= 2,
              refreshedTabs[0].descriptor.isSelected,
              refreshedTabs[0].descriptor.title == tab.descriptor.title else {
            return nil
        }
        if triggerCloseTabViaMenuBar(processID: application.processIdentifier) {
            return "selectThenMenuCloseTab"
        }
        return nil
    }

    private func enableEnhancedAccessibilityIfNeeded(processID: pid_t) -> Bool {
        let axApp = AXUIElementCreateApplication(processID)
        if booleanAttribute(Self.enhancedUserInterfaceAttribute as String, from: axApp) == true {
            return false
        }
        return AXUIElementSetAttributeValue(
            axApp,
            Self.enhancedUserInterfaceAttribute,
            kCFBooleanTrue
        ) == .success
    }

    private func restoreEnhancedAccessibility(processID: pid_t) {
        let axApp = AXUIElementCreateApplication(processID)
        _ = AXUIElementSetAttributeValue(
            axApp,
            Self.enhancedUserInterfaceAttribute,
            kCFBooleanFalse
        )
    }

    private func matchingWindowElement(
        processID: pid_t,
        windowIDs: Set<WindowID>
    ) -> AXUIElement? {
        let axApp = AXUIElementCreateApplication(processID)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else {
            return nil
        }
        return windows.first { window in
            windowID(for: window).map(windowIDs.contains) == true
        }
    }

    private func inspectTabs(in window: AXUIElement) -> [InspectedTab] {
        var queue: [(element: AXUIElement, depth: Int)] = [(window, 0)]
        var visitedCount = 0
        var fallbackTabButtons: [AXUIElement] = []

        while !queue.isEmpty && visitedCount < 160 {
            let current = queue.removeFirst()
            visitedCount += 1

            let role = stringAttribute(kAXRoleAttribute, from: current.element)
            if role == "AXWebArea" ||
                role == kAXMenuBarRole ||
                role == kAXTextFieldRole ||
                role == kAXComboBoxRole ||
                role == kAXStaticTextRole ||
                role == kAXImageRole {
                continue
            }

            if role == kAXTabGroupRole {
                let selectedChildren = elementArrayAttribute(kAXSelectedChildrenAttribute, from: current.element) ?? []
                let tabElements = extractTabElements(fromTabGroup: current.element)
                if !tabElements.isEmpty {
                    return buildInspectedTabs(
                        from: tabElements,
                        selectedChildren: selectedChildren
                    )
                }
            }

            if stringAttribute(kAXSubroleAttribute, from: current.element) == "AXTabButton" {
                fallbackTabButtons.append(current.element)
                continue
            }

            guard current.depth < 6,
                  let childElements = elementArrayAttribute(kAXChildrenAttribute, from: current.element) else {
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
        if let tabs = elementArrayAttribute(kAXTabsAttribute, from: tabGroup), !tabs.isEmpty {
            return tabs
        }
        guard let children = elementArrayAttribute(kAXChildrenAttribute, from: tabGroup) else {
            return []
        }
        return children.filter { element in
            let role = stringAttribute(kAXRoleAttribute, from: element)
            let subrole = stringAttribute(kAXSubroleAttribute, from: element)
            return subrole == "AXTabButton" || role == kAXRadioButtonRole
        }
    }

    private func buildInspectedTabs(
        from elements: [AXUIElement],
        selectedChildren: [AXUIElement]
    ) -> [InspectedTab] {
        elements.enumerated().map { index, element in
            let title = stringAttribute(kAXTitleAttribute, from: element) ??
                stringAttribute(kAXDescriptionAttribute, from: element) ??
                ""
            let selectedAttr = booleanAttribute(kAXSelectedAttribute, from: element) == true
            let valueSelected = intAttribute(kAXValueAttribute, from: element) == 1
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
               stringAttribute(kAXRoleAttribute, from: current.element) == kAXButtonRole {
                buttons.append(current.element)
                continue
            }
            guard current.depth < 3,
                  let children = elementArrayAttribute(kAXChildrenAttribute, from: current.element) else {
                continue
            }
            for child in children {
                queue.append((child, current.depth + 1))
            }
        }

        let isOnlyButton = buttons.count == 1
        return buttons.first { button in
            BrowserInitialTabCleanupPolicy.isCloseTabButton(
                title: stringAttribute(kAXTitleAttribute, from: button),
                description: stringAttribute(kAXDescriptionAttribute, from: button),
                subrole: stringAttribute(kAXSubroleAttribute, from: button),
                isOnlyButtonInTab: isOnlyButton
            )
        }
    }

    private func triggerCloseTabViaMenuBar(processID: pid_t) -> Bool {
        let axApp = AXUIElementCreateApplication(processID)
        guard let menuBar = elementAttribute(kAXMenuBarAttribute, from: axApp),
              let topItems = elementArrayAttribute(kAXChildrenAttribute, from: menuBar),
              topItems.count > 1 else {
            return false
        }
        let withoutApple = Array(topItems.dropFirst())
        let ordered = withoutApple.count > 1
            ? [withoutApple[1], withoutApple[0]] + Array(withoutApple.dropFirst(2))
            : withoutApple

        for topItem in ordered {
            guard let submenus = elementArrayAttribute(kAXChildrenAttribute, from: topItem) else {
                continue
            }
            for submenu in submenus {
                guard let items = elementArrayAttribute(kAXChildrenAttribute, from: submenu) else {
                    continue
                }
                if let match = items.first(where: { item in
                    BrowserInitialTabCleanupPolicy.isCloseTabMenuItem(
                        title: stringAttribute(kAXTitleAttribute, from: item),
                        commandChar: stringAttribute(kAXMenuItemCmdCharAttribute, from: item),
                        commandModifiers: intAttribute(kAXMenuItemCmdModifiersAttribute, from: item),
                        enabled: booleanAttribute(kAXEnabledAttribute, from: item)
                    )
                }) {
                    return AXUIElementPerformAction(match, kAXPressAction as CFString) == .success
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

    private func elementAttribute(_ attribute: String, from element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private func elementArrayAttribute(_ attribute: String, from element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let array = value as? [AXUIElement] else {
            return nil
        }
        return array
    }

    private func stringAttribute(_ attribute: String, from element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private func intAttribute(_ attribute: String, from element: AXUIElement) -> Int? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return (value as? NSNumber)?.intValue
    }

    private func booleanAttribute(_ attribute: String, from element: AXUIElement) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return (value as? NSNumber)?.boolValue
    }

    private func windowID(for window: AXUIElement) -> WindowID? {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, "AXWindowNumber" as CFString, &value) == .success,
           let number = value as? NSNumber {
            return number.uint32Value
        }
        guard let getWindowID else {
            return nil
        }
        var windowID = CGWindowID(0)
        return getWindowID(window, &windowID) == .success ? windowID : nil
    }
}
