import AppKit

/// Everything that people rarely do with a collection or an app.
enum BubbleMenu {
    static func menu(for element: BubbleScene.Element, _ model: CollectionsPageModel) -> NSMenu? {
        switch element {
        case .app(let id):
            return model.content.app(id).map { menu(for: $0.app, model) }
        case .title(let id), .menu(let id), .bubble(let id), .addButton(let id):
            return id.collectionID.map { menu(for: $0, model) }
        }
    }

    private static func menu(for id: UUID, _ model: CollectionsPageModel) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(BlockMenuItem("Rename") { model.renamedID = id })
        menu.addItem(BlockMenuItem("Switch to This Collection") { model.switchTo(id) })
        menu.addItem(BlockMenuItem("Show Its Desktops") { model.showDesktops(of: id) })
        menu.addItem(.separator())
        menu.addItem(BlockMenuItem("Move Up", isEnabled: model.canMove(id, by: -1)) { model.move(id, by: -1) })
        menu.addItem(BlockMenuItem("Move Down", isEnabled: model.canMove(id, by: 1)) { model.move(id, by: 1) })
        menu.addItem(.separator())
        menu.addItem(BlockMenuItem("Remove", isEnabled: model.canRemove) { model.remove(id) })
        return menu
    }

    private static func menu(for app: SettingsApp, _ model: CollectionsPageModel) -> NSMenu {
        let settings = model.appSettings
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(BlockMenuItem("Options...") { model.openAppID = app.id })
        menu.addItem(.separator())
        for place in settings.allPlaces {
            let isOn = app.places.contains(place)
            let item = BlockMenuItem(settings.name(of: place)) { settings.setPlace(place, of: app, isOn: !isOn) }
            item.state = isOn ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(BlockMenuItem("Show in Finder") { settings.showInFinder(app) })
        return menu
    }
}

/// A menu item that calls a function.
private final class BlockMenuItem: NSMenuItem {
    private let perform: () -> Void

    init(_ title: String, isEnabled: Bool = true, _ perform: @escaping () -> Void) {
        self.perform = perform
        super.init(title: title, action: #selector(choose), keyEquivalent: "")
        target = self
        self.isEnabled = isEnabled
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func choose() {
        perform()
    }
}
