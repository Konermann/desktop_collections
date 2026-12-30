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
        guard let menuBar = axApp.element(kAXMenuBarAttribute),
              let topLevelItems = menuBar.elements(kAXChildrenAttribute),
              !topLevelItems.isEmpty else {
            return false
        }

        // Skip index 0 (Apple menu) and search File / early menus first for low latency.
        for topItem in prioritizedMenuBarItems(topLevelItems) {
            if let match = ApplicationMenuCommandPolicy.newWindowItem(
                in: submenu(of: topItem) ?? [],
                shortcut: expectedShortcut,
                describe: describe,
                submenu: submenu
            ) {
                return match.perform(kAXPressAction)
            }
        }
        return false
    }

    private func describe(_ item: AXUIElement) -> MenuEntry {
        MenuEntry(
            title: item.string(kAXTitleAttribute),
            commandChar: item.string(kAXMenuItemCmdCharAttribute),
            commandModifiers: item.integer(kAXMenuItemCmdModifiersAttribute),
            isEnabled: item.boolean(kAXEnabledAttribute)
        )
    }

    private func submenu(of item: AXUIElement) -> [AXUIElement]? {
        guard let menus = item.elements(kAXChildrenAttribute), !menus.isEmpty else {
            return nil
        }
        return menus.flatMap { $0.elements(kAXChildrenAttribute) ?? [] }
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
}
