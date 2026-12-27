import SwiftUI

/// What the page "Links" shows.
final class LinksPageModel: ObservableObject {
    struct Target: Identifiable {
        let id: UUID
        let name: String
        let icon: NSImage
    }

    /// The browser and the editor of a collection. Nothing for a kind of link that other apps get.
    struct Collection: Identifiable {
        let id: UUID
        let name: String
        let color: BubbleColor
        let browsers: PopUpMenu?
        let editors: PopUpMenu?
    }

    struct State {
        var webLinks = LinkRoutingControlState(isActive: false, canChange: false, statusText: "")
        var editorLinks = LinkRoutingControlState(isActive: false, canChange: false, statusText: "")
        var preferredBrowser = PopUpMenu()
        var usesOtherBrowsersOfCollection = true
        var collections: [Collection] = []
        var targets: [Target] = []
        var checksLinks = true
    }

    private static let previousDefaultID = "previous-default"

    private unowned let app: AppCoordinator
    @Published private(set) var state = State()

    init(app: AppCoordinator) {
        self.app = app
    }

    var appSettings: AppSettingsController {
        app.appSettingsController
    }

    func refresh() {
        // Somebody may have added a copy of a browser with Parall since the last look.
        app.switcherCoordinator.appIdentityService.parallShortcutAppsCache = nil
        var state = State()
        state.webLinks = app.linkRoutingController.controlState()
        state.editorLinks = app.codeLinkRoutingController.controlState()
        state.preferredBrowser = preferredBrowserMenu()
        state.usesOtherBrowsersOfCollection = app.settings.linkRoutingUseAnyAssignedBrowserFallback ?? true
        state.collections = app.settings.configurations.map { collection in
            Collection(
                id: collection.id,
                name: collection.name,
                color: BubbleColor(of: collection),
                browsers: app.collectionLinkApps.browserMenu(for: collection),
                editors: app.collectionLinkApps.editorMenu(for: collection)
            )
        }
        state.targets = (app.settings.appLinkTargets ?? []).map(target)
        state.checksLinks = app.settings.sanitizeIncomingAppLinks ?? true
        self.state = state
    }

    // MARK: Web links

    func setWebLinks(_ isOn: Bool) {
        app.linkRoutingController.setRoutingEnabled(isOn)
        refresh()
    }

    private func preferredBrowserMenu() -> PopUpMenu {
        let resolver = app.linkRoutingController.resolver
        let previous = resolver.baselineBrowser().map { BrowserFamilyClassifier.displayName(for: $0.family) }
        let selected = app.settings.linkRoutingPreferredBrowserFamily
        let families = Set(resolver.availableBrowserFamilies() + [selected].compactMap { $0 })
        let entries = families
            .map { PopUpMenu.Entry(id: $0, title: BrowserFamilyClassifier.displayName(for: $0)) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let automatic = PopUpMenu.Entry(
            id: Self.previousDefaultID,
            title: previous.map { "Previous Default (\($0))" } ?? "Previous Default"
        )
        return PopUpMenu(entries: [automatic] + entries, selectedID: selected ?? Self.previousDefaultID)
    }

    func setPreferredBrowser(_ id: String) {
        let family = id == Self.previousDefaultID ? nil : id
        app.settingsService.setLinkRoutingPreferredBrowserFamily(family)
        didChange(family.map {
            "\(BrowserFamilyClassifier.displayName(for: $0)) is the preferred browser."
        } ?? "Your previous default browser is the preferred one.")
    }

    func setUsesOtherBrowsersOfCollection(_ isOn: Bool) {
        app.settingsService.setLinkRoutingUseAnyAssignedBrowserFallback(isOn)
        didChange(isOn
            ? "Another browser of the collection opens links if the preferred one is missing."
            : "Links always open in the preferred browser.")
    }

    // MARK: Editor links

    func setEditorLinks(_ isOn: Bool) {
        app.codeLinkRoutingController.setRoutingEnabled(isOn)
        refresh()
    }

    // MARK: Collections

    func setBrowser(_ id: String, of collection: Collection) {
        if let index = app.settings.configurations.firstIndex(where: { $0.id == collection.id }) {
            app.collectionLinkApps.setBrowser(id, collectionIndex: index)
        }
    }

    func setEditor(_ id: String, of collection: Collection) {
        if let index = app.settings.configurations.firstIndex(where: { $0.id == collection.id }) {
            app.collectionLinkApps.setEditor(id, collectionIndex: index)
        }
    }

    // MARK: Links to apps

    private func target(_ target: AppLinkTarget) -> Target {
        let url = app.routedApplicationResolver.resolve(target.application)?.launchURL
        return Target(
            id: target.id,
            name: target.application.name,
            icon: url.flatMap { SwitcherIconCache.shared.icon(forFilePath: $0.path) } ??
                NSImage(named: NSImage.applicationIconName) ?? NSImage()
        )
    }

    private func reference(for settingsApp: SettingsApp) -> RoutedApplicationReference? {
        var reference = app.routedApplicationResolver.resolve(settingsApp.entry)?.reference
        reference?.name = settingsApp.name
        return reference
    }

    private func targetID(of settingsApp: SettingsApp) -> UUID? {
        let targets = app.settings.appLinkTargets ?? []
        guard !targets.isEmpty, let reference = reference(for: settingsApp) else {
            return nil
        }
        return targets.first {
            $0.application.id == reference.id || $0.application.bundlePath == reference.bundlePath
        }?.id
    }

    func isTarget(_ settingsApp: SettingsApp) -> Bool {
        targetID(of: settingsApp) != nil
    }

    /// Links can open this app, or no longer.
    func toggleTarget(_ settingsApp: SettingsApp) {
        if let id = targetID(of: settingsApp) {
            removeTarget(id)
        } else if let reference = reference(for: settingsApp) {
            ApplicationLinkSettingsMutations.addTarget(for: reference, settings: &app.settings)
            didChange("Links can open \(reference.name) now.")
        } else {
            app.setStatus("Links cannot open \(settingsApp.name).", isError: true)
        }
    }

    func copyLink(to target: Target) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            "\(IncomingLinkPolicy.desktopCollectionsScheme)://open/\(target.id.uuidString)",
            forType: .string
        )
        app.setStatus("Copied the link to \(target.name).")
    }

    func removeTarget(_ id: UUID) {
        ApplicationLinkSettingsMutations.removeTarget(id: id, settings: &app.settings)
        didChange("App removed. Its links no longer work.")
    }

    // MARK: Safety

    /// Asks before it turns the check off.
    func setChecksLinks(_ isOn: Bool) {
        guard !isOn else {
            app.settings.sanitizeIncomingAppLinks = true
            didChange("Links to editors and apps are checked.")
            return
        }
        guard let window = app.window else {
            return
        }
        let alert = NSAlert()
        alert.messageText = "Stop checking links?"
        alert.informativeText = "Links from websites and messages could then start actions in your editor and in the apps of this list, without asking you. Commands and other apps stay blocked."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Stop Checking")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else {
                return
            }
            app.settings.sanitizeIncomingAppLinks = false
            didChange("Links to editors and apps are no longer checked.")
        }
    }

    private func didChange(_ message: String) {
        app.saveSettings()
        refresh()
        app.logChange(message)
    }
}
