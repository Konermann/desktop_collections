import AppKit

/// Reads and changes where apps appear and how they behave.
final class AppSettingsController {
    private unowned let app: AppCoordinator
    /// A page still shows this app after somebody has taken it out there.
    private(set) var lastChangedApp: SettingsApp?

    init(app: AppCoordinator) {
        self.app = app
    }

    private var identities: SwitcherAppIdentityLookupController {
        app.switcherCoordinator.appIdentityLookupController
    }

    private var runningRecords: [SwitcherRunningAppRecord] {
        app.switcherCoordinator.settingsAppSnapshotController.snapshot().runningRecords
    }

    // MARK: Reading

    func apps(in place: AppPlace) -> [SettingsApp] {
        sorted(settingsApps(entries(in: place)))
    }

    /// Every app that is somewhere.
    func appsWithPlace() -> [SettingsApp] {
        var known: Set<String> = []
        return sorted(settingsApps(allPlaces.flatMap(entries).filter { known.insert($0.id).inserted }))
    }

    func settingsApp(_ entry: SwitcherKnownApp) -> SettingsApp {
        settingsApps([entry])[0]
    }

    private func settingsApps(_ entries: [SwitcherKnownApp]) -> [SettingsApp] {
        let records = runningRecords
        var places: [String: Set<AppPlace>] = [:]
        for place in allPlaces {
            for entry in self.entries(in: place) {
                places[entry.id, default: []].insert(place)
            }
        }
        return entries.map { settingsApp($0, places: places[$0.id] ?? [], runningRecords: records) }
    }

    private func settingsApp(
        _ entry: SwitcherKnownApp,
        places: Set<AppPlace>,
        runningRecords records: [SwitcherRunningAppRecord]
    ) -> SettingsApp {
        SettingsApp(
            entry: entry,
            name: identities.switcherDisplayName(for: entry),
            isRunning: identities.switcherRunningRecord(forStoredID: entry.id, runningRecords: records) != nil,
            places: places,
            opensWindowPerCollection: app.collectionWindowController.ownWindowApps.contains(
                id: entry.id,
                launchURL: identities.switcherLaunchURL(for: entry)
            ),
            icon: { [unowned self] in icon(for: entry, runningRecords: records) }
        )
    }

    func isHidden(_ id: String) -> Bool {
        identities.currentSwitcherBlocklist.contains { $0.id == id }
    }

    /// Running apps without a place. The switcher shows them beside every collection.
    func appsWithoutPlace() -> [SettingsApp] {
        let assigned = Set(allPlaces.flatMap(entries).map(\.id))
        let records = identities.recordsNotAssigned(in: runningRecords, storedIDs: assigned)
        return sorted(settingsApps(records.map(entry)))
    }

    /// Everything that can be added: running apps first, then the others.
    func knownApps() -> [SettingsApp] {
        let configured = configuredEntries()
        let running = identities.recordsNotAssigned(in: runningRecords, storedIDs: Set(configured.map(\.id))).map(entry)
        let apps = settingsApps(configured + running + installedEntries(except: configured + running))
        return sorted(apps.filter(\.isRunning)) + sorted(apps.filter { !$0.isRunning })
    }

    /// An app from the Finder.
    func app(at url: URL) -> SettingsApp? {
        let path = url.resolvingSymlinksInPath().path
        return knownApps().first { app in
            identities.switcherLaunchURL(for: app.entry)?.resolvingSymlinksInPath().path == path
        }
    }

    func name(of place: AppPlace) -> String {
        switch place {
        case .collection(let id): app.settings.configurations.first { $0.id == id }?.name ?? ""
        case .quickAccess: "Quick Access"
        case .searchOnly: "Only in search"
        case .hidden: "Hidden"
        }
    }

    /// The places in the order of the settings.
    var allPlaces: [AppPlace] {
        app.settings.configurations.map { .collection($0.id) } + [.quickAccess, .searchOnly, .hidden]
    }

    /// A hidden app is in no other place, although the settings keep them for later.
    private func entries(in place: AppPlace) -> [SwitcherKnownApp] {
        let hidden = identities.currentSwitcherBlocklist
        guard let key = key(of: place) else {
            return hidden.map { SwitcherKnownApp(id: $0.id, name: $0.name) }
        }
        let hiddenIDs = Set(hidden.map(\.id))
        return (app.settings.switcherCollectionApps?[key] ?? []).filter { !hiddenIDs.contains($0.id) }
    }

    private func key(of place: AppPlace) -> String? {
        switch place {
        case .collection(let id): id.uuidString
        case .quickAccess: AppCoordinator.switcherQuickAccessKey
        case .searchOnly: AppCoordinator.switcherSearchOnlyKey
        case .hidden: nil
        }
    }

    private func sorted(_ apps: [SettingsApp]) -> [SettingsApp] {
        apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Two running copies without anything that tells them apart carry their process ID.
    private func entry(for record: SwitcherRunningAppRecord) -> SwitcherKnownApp {
        let name = identities.switcherOriginalName(for: record)
        return SwitcherKnownApp(
            id: record.id,
            name: record.usesRuntimeIdentifier ? "\(name) (PID \(record.application.processIdentifier))" : name
        )
    }

    /// Every app that the settings file mentions.
    func configuredEntries() -> [SwitcherKnownApp] {
        let settings = app.settings
        var entries = (settings.switcherCollectionApps ?? [:]).values.joined() +
            (settings.switcherWindowPerCollectionApps ?? []) +
            (settings.switcherSharedWindowApps ?? []) +
            self.entries(in: .hidden)
        entries += (settings.switcherAppDisplayNames ?? [:]).map { SwitcherKnownApp(id: $0.key, name: $0.value) }
        let browsers = settings.configurations.map(\.preferredBrowser) + [settings.linkRoutingFallbackBrowser]
        entries += browsers.compactMap { $0 }.map { SwitcherKnownApp(id: $0.id, name: $0.name) }
        let editors = settings.configurations.compactMap(\.preferredCodeEditor) + settings.previousEditors
        entries += editors.map { SwitcherKnownApp(id: $0.id, name: $0.name) }
        entries += (settings.appLinkTargets ?? []).map {
            SwitcherKnownApp(id: $0.application.id, name: $0.application.name)
        }

        var known: Set<String> = []
        return entries.filter { known.insert($0.id).inserted }
    }

    private func installedEntries(except known: [SwitcherKnownApp]) -> [SwitcherKnownApp] {
        let knownIDs = Set(known.map(\.id))
        let knownPaths = Set(known.compactMap { identities.normalizedPath(identities.switcherLaunchURL(for: $0)) })
        let copies = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        return InstalledApplications.urls().compactMap { url in
            // A running Safari reports the target of the link in /Applications.
            let path = url.resolvingSymlinksInPath().path
            guard !knownPaths.contains(url.path), !knownPaths.contains(path) else {
                return nil
            }
            let copy = copies.first { $0.bundlePath == url.standardizedFileURL.path }
            let entry = SwitcherKnownApp(
                id: copy?.bundleID ?? path,
                name: copy?.displayName ?? url.deletingPathExtension().lastPathComponent
            )
            return knownIDs.contains(entry.id) ? nil : entry
        }
    }

    func icon(for entry: SwitcherKnownApp, runningRecords: [SwitcherRunningAppRecord]) -> NSImage {
        let icons = SwitcherIconCache.shared
        if let record = runningRecords.first(where: { $0.aliases.contains(entry.id) }),
           let icon = record.iconPathOverride.flatMap(icons.icon(forFilePath:)) ??
           icons.icon(forApplication: record.application) {
            return icon
        }
        return identities.switcherLaunchURL(for: entry).flatMap { icons.icon(forFilePath: $0.path) } ??
            icons.icon(forFilePath: entry.id) ??
            NSImage(named: NSImage.applicationIconName) ??
            NSImage()
    }

    // MARK: Changing

    func setPlace(_ place: AppPlace, of settingsApp: SettingsApp, isOn: Bool) {
        let name = settingsApp.name
        let message = switch place {
        case .hidden: isOn ? "\(name) is hidden." : "\(name) can appear in the switcher again."
        case .searchOnly where isOn: "\(name) is only in search."
        default: isOn ? "Added \(name) to \(self.name(of: place))." : "Removed \(name) from \(self.name(of: place))."
        }
        change(settingsApp, message) {
            if let key = key(of: place) {
                app.settingsService.setSwitcherApplication(settingsApp.entry, inCollectionKey: key, isOn: isOn)
            } else {
                app.settingsService.setSwitcherApplicationHidden(settingsApp.entry, isHidden: isOn)
            }
        }
    }

    /// Puts an app into exactly these places. If it is hidden, it keeps the others for later.
    func setPlaces(_ places: Set<AppPlace>, of settingsApp: SettingsApp) {
        guard !places.contains(.hidden) else {
            setPlace(.hidden, of: settingsApp, isOn: true)
            return
        }
        let names = allPlaces.filter(places.contains).map(name)
        let message = names.isEmpty ? "\(settingsApp.name) is in no collection." : "\(settingsApp.name) is in \(names.listed)."
        change(settingsApp, message) {
            app.settingsService.setSwitcherApplication(settingsApp.entry, inCollectionKeys: Set(places.compactMap(key)))
        }
    }

    func setOpensWindowPerCollection(_ isOn: Bool, for settingsApp: SettingsApp) {
        let name = settingsApp.name
        change(settingsApp, isOn ? "\(name) gets a window in each collection." : "\(name) uses the same window everywhere.") {
            let isStandard = isOn == app.collectionWindowController.ownWindowApps.isIncludedFromTheStart(
                id: settingsApp.id,
                launchURL: identities.switcherLaunchURL(for: settingsApp.entry)
            )
            app.settingsService.setSwitcherApplicationWindowPerCollection(settingsApp.entry, isStandard ? nil : isOn)
        }
    }

    /// An empty name brings back the original one.
    func rename(_ settingsApp: SettingsApp, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let isOriginal = name.isEmpty || name == settingsApp.entry.name
        let message = isOriginal
            ? "\(settingsApp.entry.name) has its own name again."
            : "Renamed \(settingsApp.name) to \(name)."
        change(settingsApp, message) {
            app.settingsService.setSwitcherAppDisplayName(isOriginal ? nil : name, for: settingsApp.id)
        }
    }

    func showInFinder(_ settingsApp: SettingsApp) {
        guard let url = identities.switcherLaunchURL(for: settingsApp.entry) else {
            app.setStatus("\(settingsApp.name) is not on this Mac.", isError: true)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func askToForget(_ settingsApp: SettingsApp) {
        guard let window = app.window else {
            return
        }
        let alert = NSAlert()
        alert.messageText = "Forget \(settingsApp.name)?"
        alert.informativeText = "Desktop Collections removes the app from all collections, from the links and from the statistics. The app itself stays on your Mac."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Forget")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn {
                self?.forget(settingsApp)
            }
        }
    }

    private func forget(_ settingsApp: SettingsApp) {
        change(settingsApp, "Forgot \(settingsApp.name).") {
            app.settingsService.forgetSwitcherApplication(id: settingsApp.id)
            app.switcherCoordinator.usageController.removeStatistics(forAppIDs: [settingsApp.id])
            app.switcherCoordinator.appUsageOrder.removeValue(forKey: settingsApp.id)
        }
        forgetUndo()
    }

    /// Looks for apps again, also for new copies of one.
    func reload() {
        app.switcherCoordinator.appIdentityService.clearCaches()
        _ = app.switcherCoordinator.settingsAppSnapshotController.snapshot(forceRefresh: true)
    }

    private func change(_ settingsApp: SettingsApp, _ message: String, _ change: () -> Void) {
        let choices = AppChoices(app.settings)
        change()
        lastChangedApp = self.settingsApp(settingsApp.entry)
        offerUndo(to: choices)
        didChange(message)
    }

    private func didChange(_ message: String) {
        app.saveSettings()
        app.invalidateSwitcherPlacementStatusCache()
        app.switcherCoordinator.optionsController.refreshVisibleSwitcher(closesWithoutItems: true)
        app.settingsWindowCoordinator.refreshSelectedPage()
        app.logChange(message)
    }

    // MARK: Undo

    private var undoManager: UndoManager? {
        app.window?.undoManager
    }

    private func offerUndo(to previous: AppChoices) {
        undoManager?.registerUndo(withTarget: self) { controller in
            let undone = AppChoices(controller.app.settings)
            previous.apply(to: &controller.app.settings)
            controller.lastChangedApp = controller.lastChangedApp.map { controller.settingsApp($0.entry) }
            // While it undoes something, the manager keeps this for Redo.
            controller.offerUndo(to: undone)
            controller.didChange("Went back to the apps from before.")
        }
    }

    /// After a change that these steps know nothing about.
    func forgetUndo() {
        undoManager?.removeAllActions(withTarget: self)
    }
}

/// Everything that the settings of an app can change.
private struct AppChoices {
    private let collectionApps: [String: [SwitcherKnownApp]]?
    private let blocklist: [SwitcherBlockedApp]?
    private let windowPerCollectionApps: [SwitcherKnownApp]?
    private let sharedWindowApps: [SwitcherKnownApp]?
    private let displayNames: [String: String]?

    init(_ settings: AppSettings) {
        collectionApps = settings.switcherCollectionApps
        blocklist = settings.switcherBlocklist
        windowPerCollectionApps = settings.switcherWindowPerCollectionApps
        sharedWindowApps = settings.switcherSharedWindowApps
        displayNames = settings.switcherAppDisplayNames
    }

    func apply(to settings: inout AppSettings) {
        settings.switcherCollectionApps = collectionApps
        settings.switcherBlocklist = blocklist
        settings.switcherWindowPerCollectionApps = windowPerCollectionApps
        settings.switcherSharedWindowApps = sharedWindowApps
        settings.switcherAppDisplayNames = displayNames
    }
}
