import SwiftUI

/// The entries of a pop-up button.
struct PopUpMenu: Equatable {
    struct Entry: Equatable {
        let id: String
        let title: String
        var icon: NSImage?
    }

    /// The first one stands for the automatic choice and gets a line below it.
    var entries: [Entry] = []
    var selectedID = ""
}

/// A pop-up button with icons, which a SwiftUI picker does not draw.
struct PopUpMenuButton: NSViewRepresentable {
    let title: String
    let menu: PopUpMenu
    let choose: (String) -> Void

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.didChoose(_:))
        button.setAccessibilityLabel(title)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.choose = choose
        guard context.coordinator.shownMenu != menu else {
            return
        }
        context.coordinator.shownMenu = menu
        button.removeAllItems()
        for (index, entry) in menu.entries.enumerated() {
            if index == 1 {
                button.menu?.addItem(.separator())
            }
            button.menu?.addItem(item(for: entry))
        }
        button.selectItem(at: button.indexOfItem(withRepresentedObject: menu.selectedID))
    }

    private func item(for entry: PopUpMenu.Entry) -> NSMenuItem {
        let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
        item.representedObject = entry.id
        item.image = entry.icon
        return item
    }

    /// As wide as the chosen entry, like in System Settings. AppKit makes room for the longest one.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        if let chosen = menu.entries.first(where: { $0.id == menu.selectedID }) {
            button.menu?.addItem(item(for: chosen))
        }
        let size = button.intrinsicContentSize
        return CGSize(width: min(size.width, proposal.width ?? size.width), height: size.height)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject {
        fileprivate var choose: (String) -> Void = { _ in }
        fileprivate var shownMenu: PopUpMenu?

        @objc fileprivate func didChoose(_ sender: NSPopUpButton) {
            if let id = sender.selectedItem?.representedObject as? String {
                shownMenu?.selectedID = id
                choose(id)
            }
        }
    }
}

extension NSImage {
    /// A copy in the size of a menu entry.
    func menuIcon() -> NSImage? {
        let icon = copy() as? NSImage
        icon?.size = NSSize(width: 16, height: 16)
        return icon
    }
}
