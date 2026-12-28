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
            button.menu?.addItem(entry.menuItem)
        }
        button.selectItem(at: button.indexOfItem(withRepresentedObject: menu.selectedID))
    }

    /// As wide as the chosen entry, like in System Settings. AppKit makes room for the longest one.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        let size = context.coordinator.size(for: menu.entries.first { $0.id == menu.selectedID })
        return CGSize(width: min(size.width, proposal.width ?? size.width), height: size.height)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject {
        fileprivate var choose: (String) -> Void = { _ in }
        fileprivate var shownMenu: PopUpMenu?
        private var measured: (title: String, hasIcon: Bool, size: CGSize)?

        @objc fileprivate func didChoose(_ sender: NSPopUpButton) {
            if let id = sender.selectedItem?.representedObject as? String {
                shownMenu?.selectedID = id
                choose(id)
            }
        }

        /// SwiftUI asks for it several times in a row, and AppKit takes long to measure a button.
        fileprivate func size(for entry: PopUpMenu.Entry?) -> CGSize {
            let title = entry?.title ?? "", hasIcon = entry?.icon != nil
            if let measured, measured.title == title, measured.hasIcon == hasIcon {
                return measured.size
            }
            let button = NSPopUpButton(frame: .zero, pullsDown: false)
            if let entry {
                button.menu?.addItem(entry.menuItem)
            }
            let size = button.intrinsicContentSize
            measured = (title, hasIcon, size)
            return size
        }
    }
}

private extension PopUpMenu.Entry {
    var menuItem: NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.representedObject = id
        item.image = icon
        return item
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
