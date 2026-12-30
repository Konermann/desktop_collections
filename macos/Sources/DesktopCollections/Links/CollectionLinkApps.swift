import AppKit

/// The browser and the editor that a collection uses for links.
final class CollectionLinkApps {
    private static let automaticID = "automatic"

    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    /// - Returns: Nothing while other apps get the web links.
    func browserMenu(for collection: DesktopConfiguration) -> PopUpMenu? {
        guard app.linkRoutingController.controlState().isActive else {
            return nil
        }
        let resolver = app.linkRoutingController.resolver
        let browsers = resolver.availableBrowsers(for: collection)
        return menu(
            automatic: resolver.automaticBrowser(for: collection).map { name($0.reference.name, id: $0.reference.id, at: $0.launchURL) },
            apps: browsers.map { ($0.reference.bundlePath, $0.reference.id, $0.reference.name, $0.launchURL) },
            selected: collection.preferredBrowser.map { ($0.bundlePath, $0.id, $0.name) }
        )
    }

    func editorMenu(for collection: DesktopConfiguration) -> PopUpMenu? {
        guard app.codeLinkRoutingController.controlState().isActive else {
            return nil
        }
        let resolver = app.codeLinkRoutingController.resolver
        let editors = resolver.availableEditors(for: collection)
        return menu(
            automatic: resolver.automaticEditor(for: collection).map { name($0.reference.name, id: $0.reference.id, at: $0.launchURL) },
            apps: editors.map { ($0.reference.bundlePath, $0.reference.id, $0.reference.name, $0.launchURL) },
            selected: collection.preferredCodeEditor.map { ($0.bundlePath, $0.id, $0.name) }
        )
    }

    func setBrowser(_ id: String, collectionIndex index: Int) {
        let collection = app.settings.configurations[index]
        let browser = app.linkRoutingController.resolver.availableBrowsers(for: collection)
            .map(\.reference)
            .first { Self.key(path: $0.bundlePath, id: $0.id) == id }
        guard browser != nil || id == Self.automaticID else {
            return
        }
        try? app.settingsService.setPreferredBrowser(browser, configurationIndex: index)
        didChange(browser?.name, for: collection, automatic: "one of its browsers")
    }

    func setEditor(_ id: String, collectionIndex index: Int) {
        let collection = app.settings.configurations[index]
        let editor = app.codeLinkRoutingController.resolver.availableEditors(for: collection)
            .map(\.reference)
            .first { Self.key(path: $0.bundlePath, id: $0.id) == id }
        guard editor != nil || id == Self.automaticID else {
            return
        }
        try? ApplicationLinkSettingsMutations.setPreferredCodeEditor(
            editor,
            configurationIndex: index,
            settings: &app.settings
        )
        didChange(editor?.name, for: collection, automatic: "one of its editors")
    }

    private func didChange(_ name: String?, for collection: DesktopConfiguration, automatic: String) {
        app.saveSettings()
        app.settingsWindowCoordinator.refreshSelectedPage()
        app.logChange("Links open in \(name ?? automatic) while you are in \(collection.name).")
    }

    /// The name that the app has everywhere else in the settings.
    private func name(_ original: String, id: String, at url: URL) -> String {
        let identities = app.switcherCoordinator.appIdentityLookupController
        return identities.customSwitcherAppName(for: id) ?? identities.customSwitcherAppName(for: url.path) ?? original
    }

    private typealias Selection = (path: String?, id: String, name: String)

    private func menu(
        automatic: String?,
        apps: [(path: String?, id: String, name: String, url: URL)],
        selected: Selection?
    ) -> PopUpMenu {
        var entries = [PopUpMenu.Entry(
            id: Self.automaticID,
            title: automatic.map { "Automatic (\($0))" } ?? "Automatic"
        )]
        let names = apps.map { (name: name($0.name, id: $0.id, at: $0.url), url: $0.url) }
        entries += zip(apps, Self.titles(for: names)).map { app, title in
            PopUpMenu.Entry(
                id: Self.key(path: app.path, id: app.id),
                title: title,
                icon: SwitcherIconCache.shared.icon(forFilePath: app.url.path)?.menuIcon()
            )
        }
        guard let selected else {
            return PopUpMenu(entries: entries, selectedID: Self.automaticID)
        }
        let key = Self.key(path: selected.path, id: selected.id)
        if !entries.contains(where: { $0.id == key }) {
            entries.append(PopUpMenu.Entry(id: key, title: "\(selected.name) (not on this Mac)"))
        }
        return PopUpMenu(entries: entries, selectedID: key)
    }

    /// A second copy of an app often has the same name. Then the names of the files tell them apart, as in
    /// Finder, and if those are the same as well, their folders.
    static func titles(for apps: [(name: String, url: URL)]) -> [String] {
        func isShared(_ name: String, in names: [String]) -> Bool {
            names.filter { $0 == name }.count > 1
        }
        let names = apps.map(\.name)
        let titles = apps.map { app in
            isShared(app.name, in: names) ? app.url.deletingPathExtension().lastPathComponent : app.name
        }
        return zip(apps, titles).map { app, title in
            let folder = app.url.deletingLastPathComponent().path as NSString
            return isShared(title, in: titles) ? "\(title) (\(folder.abbreviatingWithTildeInPath))" : title
        }
    }

    private static func key(path: String?, id: String) -> String {
        path.map { RoutedApplicationPathPolicy.key(for: URL(fileURLWithPath: $0)) } ?? id
    }
}
