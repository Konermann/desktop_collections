import AppKit
import ApplicationServices
import Foundation

final class ApplicationWindowCommandService {
    private let inputSender: ApplicationInputSender

    init(inputSender: ApplicationInputSender = ApplicationInputSender()) {
        self.inputSender = inputSender
    }

    /// Triggers a new window semantically, preferring Accessibility Menu Bar (`AXPress`)
    /// so background apps and held physical modifiers (e.g., Cmd+Click) do not interfere.
    func triggerNewWindow(
        for application: NSRunningApplication,
        appName: String
    ) -> NewWindowCommandMethod? {
        guard !application.isTerminated else {
            return nil
        }
        if application.isHidden {
            _ = application.unhide()
        }
        if triggerNewWindowViaMenuBar(for: application, appName: appName) {
            return .accessibilityMenuBar
        }
        if inputSender.postNewWindowShortcut(for: application, appName: appName) {
            return .privateShortcut
        }
        return nil
    }

    func triggerNewWindow(
        for application: NSRunningApplication,
        appName: String,
        using method: NewWindowCommandMethod
    ) -> Bool {
        guard !application.isTerminated else {
            return false
        }
        if application.isHidden {
            _ = application.unhide()
        }
        switch method {
        case .accessibilityMenuBar:
            return triggerNewWindowViaMenuBar(for: application, appName: appName)
        case .privateShortcut:
            return inputSender.postNewWindowShortcut(for: application, appName: appName)
        }
    }

    private func triggerNewWindowViaMenuBar(
        for application: NSRunningApplication,
        appName: String
    ) -> Bool {
        guard AXIsProcessTrusted() else {
            return false
        }
        let expectedShortcut = CollectionWindowPolicy.newWindowShortcut(
            bundleIdentifier: application.bundleIdentifier,
            appName: appName
        )
        let axApp = AXUIElementCreateApplication(application.processIdentifier)
        guard let menuBar = elementAttribute(kAXMenuBarAttribute, from: axApp),
              let topLevelItems = children(of: menuBar),
              !topLevelItems.isEmpty else {
            return false
        }

        // Skip index 0 (Apple menu) and search File / early menus first for low latency.
        let orderedTopLevel = prioritizedMenuBarItems(topLevelItems)
        for topItem in orderedTopLevel {
            guard let submenus = children(of: topItem) else {
                continue
            }
            for submenu in submenus {
                guard let items = children(of: submenu) else {
                    continue
                }
                if let match = items.first(where: { item in
                    ApplicationMenuCommandPolicy.isNewWindowMenuItem(
                        title: stringAttribute(kAXTitleAttribute, from: item),
                        commandChar: stringAttribute(kAXMenuItemCmdCharAttribute, from: item),
                        commandModifiers: intAttribute(kAXMenuItemCmdModifiersAttribute, from: item),
                        enabled: booleanAttribute(kAXEnabledAttribute, from: item),
                        expectedShortcut: expectedShortcut
                    )
                }) {
                    return AXUIElementPerformAction(match, kAXPressAction as CFString) == .success
                }
            }
        }
        return false
    }

    private func prioritizedMenuBarItems(_ items: [AXUIElement]) -> [AXUIElement] {
        guard items.count > 1 else {
            return items
        }
        // Index 0 is the Apple menu; index 1 is the App menu; index 2 is typically File.
        let withoutAppleMenu = Array(items.dropFirst())
        guard withoutAppleMenu.count > 1 else {
            return withoutAppleMenu
        }
        // Check File (index 2 in original, index 1 in withoutAppleMenu) before App menu.
        var ordered: [AXUIElement] = [withoutAppleMenu[1], withoutAppleMenu[0]]
        if withoutAppleMenu.count > 2 {
            ordered.append(contentsOf: withoutAppleMenu.dropFirst(2))
        }
        return ordered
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

    private func children(of element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else {
            return nil
        }
        return children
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
}
