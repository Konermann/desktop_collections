import AppKit
import Foundation

final class MainMenuController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func installMainMenu() {
        let menu = NSMenu()
        menu.addItem(topLevelItem("Desktop Collections", submenu: makeApplicationMenu()))
        menu.addItem(topLevelItem("File", submenu: makeFileMenu()))
        menu.addItem(topLevelItem("Edit", submenu: makeEditMenu()))
        menu.addItem(topLevelItem("View", submenu: makeViewMenu()))

        let windowMenu = makeWindowMenu()
        menu.addItem(topLevelItem("Window", submenu: windowMenu))
        NSApp.windowsMenu = windowMenu

        let helpMenu = makeHelpMenu()
        menu.addItem(topLevelItem("Help", submenu: helpMenu))
        NSApp.helpMenu = helpMenu
        NSApp.mainMenu = menu
    }

    private func makeApplicationMenu() -> NSMenu {
        let menu = NSMenu(title: "Desktop Collections")
        menu.addItem(item(
            "About Desktop Collections",
            target: NSApp,
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:))
        ))
        menu.addItem(.separator())
        menu.addItem(item(
            "Settings...",
            target: app,
            action: #selector(AppCoordinator.showDesktopCollections(_:)),
            keyEquivalent: ","
        ))
        menu.addItem(.separator())

        let servicesMenu = NSMenu(title: "Services")
        menu.addItem(topLevelItem("Services", submenu: servicesMenu))
        NSApp.servicesMenu = servicesMenu
        menu.addItem(.separator())

        menu.addItem(item(
            "Hide Desktop Collections",
            target: NSApp,
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        ))
        menu.addItem(item(
            "Hide Others",
            target: NSApp,
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h",
            modifiers: [.command, .option]
        ))
        menu.addItem(item(
            "Show All",
            target: NSApp,
            action: #selector(NSApplication.unhideAllApplications(_:))
        ))
        menu.addItem(.separator())
        menu.addItem(item(
            "Restart Desktop Collections",
            target: app.systemController,
            action: #selector(SystemController.restartDesktopCollections(_:))
        ))
        menu.addItem(.separator())
        menu.addItem(item(
            "Quit Desktop Collections",
            target: NSApp,
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))
        return menu
    }

    private func makeFileMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(item(
            "Close Window",
            target: app,
            action: #selector(AppCoordinator.closeDesktopCollectionsWindow(_:)),
            keyEquivalent: "w"
        ))
        return menu
    }

    private func makeEditMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(item("Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        menu.addItem(item(
            "Redo",
            action: Selector(("redo:")),
            keyEquivalent: "z",
            modifiers: [.command, .shift]
        ))
        menu.addItem(.separator())
        menu.addItem(item("Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        menu.addItem(item("Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        menu.addItem(item("Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        menu.addItem(item("Delete", action: #selector(NSText.delete(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        return menu
    }

    private func makeViewMenu() -> NSMenu {
        let menu = NSMenu(title: "View")
        for (index, tab) in SettingsTab.allCases.enumerated() {
            let tabItem = item(
                tab.title,
                target: self,
                action: #selector(showSettingsTab(_:)),
                keyEquivalent: String(index + 1)
            )
            tabItem.identifier = NSUserInterfaceItemIdentifier(tab.rawValue)
            menu.addItem(tabItem)
        }
        menu.addItem(.separator())
        menu.addItem(item(
            "Enter Full Screen",
            action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: "f",
            modifiers: [.command, .control]
        ))
        return menu
    }

    private func makeWindowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(item("Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        menu.addItem(item("Zoom", action: #selector(NSWindow.performZoom(_:))))
        menu.addItem(.separator())
        menu.addItem(item(
            "Bring All to Front",
            target: NSApp,
            action: #selector(NSApplication.arrangeInFront(_:))
        ))
        return menu
    }

    private func makeHelpMenu() -> NSMenu {
        let menu = NSMenu(title: "Help")
        menu.addItem(item(
            "Copy Debug Log",
            target: app.systemController,
            action: #selector(SystemController.copyDebugLog(_:))
        ))
        menu.addItem(item(
            "Reveal Debug Log",
            target: app.systemController,
            action: #selector(SystemController.revealDebugLog(_:))
        ))
        return menu
    }

    @objc private func showSettingsTab(_ sender: NSMenuItem) {
        guard let rawValue = sender.identifier?.rawValue,
              let tab = SettingsTab(rawValue: rawValue) else {
            return
        }
        app.showDesktopCollectionsWindow()
        app.settingsUI.settingsWindowController.model.selectTab(tab)
    }

    private func topLevelItem(_ title: String, submenu: NSMenu) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menuItem.submenu = submenu
        return menuItem
    }

    private func item(
        _ title: String,
        target: AnyObject? = nil,
        action: Selector,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        menuItem.target = target
        menuItem.keyEquivalentModifierMask = keyEquivalent.isEmpty ? [] : modifiers
        return menuItem
    }
}
