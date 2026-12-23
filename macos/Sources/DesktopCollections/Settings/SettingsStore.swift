import Foundation

final class SettingsStore {
    static let maximumFileBytes: UInt64 = 1_048_576

    private let url: URL
    private let saveQueue = DispatchQueue(
        label: "io.github.konermann.desktopcollections.settings-store",
        qos: .utility
    )
    private let stateLock = NSLock()
    private var pendingSettings: AppSettings?
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var storedLoadProblem: String?
    private var mustKeepDamagedFile = false

    /// What to tell the user when the settings file could not be read.
    var loadProblem: String? {
        stateLock.withLock { storedLoadProblem }
    }

    var settingsURL: URL {
        url
    }

    init(url: URL? = nil) {
        self.url = url ?? Self.defaultURL()
    }

    func load(displays: [DisplayInfo]) -> AppSettings {
        stateLock.withLock { storedLoadProblem = nil }
        if FileManager.default.fileExists(atPath: url.path) {
            secureExistingSettings()
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
                guard size <= Self.maximumFileBytes else {
                    throw SettingsFileError.fileTooLarge
                }
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                var settings = try JSONDecoder().decode(AppSettings.self, from: data)
                guard !settings.configurations.isEmpty else {
                    throw SettingsFileError.emptyConfigurations
                }
                Self.prepareLoadedSettings(&settings, displays: displays)
                return settings
            } catch {
                keepDamagedFile(reason: error.localizedDescription)
            }
        }

        var settings = AppSettings(
            selectedConfigurationID: nil,
            configurations: Self.defaultConfigurations(displays: displays)
        )
        settings.selectedConfigurationID = settings.configurations.first?.id
        Self.prepareLoadedSettings(&settings, displays: displays)
        return settings
    }

    private func secureExistingSettings() {
        do {
            try SecureLocalStorage.prepareDirectory(url.deletingLastPathComponent())
            try SecureLocalStorage.hardenFile(at: url)
        } catch {
            desktopCollectionsDebugLog("could not secure the settings folder error=\(error.localizedDescription)", category: "Storage")
        }
    }

    @discardableResult
    func save(_ settings: AppSettings) -> Bool {
        let succeeded = saveQueue.sync { () -> Bool in
            pendingSaveWorkItem?.cancel()
            pendingSaveWorkItem = nil
            pendingSettings = nil
            return writeSettings(settings)
        }
        if succeeded {
            stateLock.withLock { storedLoadProblem = nil }
        }
        return succeeded
    }

    func scheduleSave(
        _ settings: AppSettings,
        delay: TimeInterval = 0.15,
        onCompletion: ((Bool) -> Void)? = nil
    ) {
        saveQueue.async { [weak self] in
            guard let self else {
                return
            }
            self.pendingSettings = settings
            self.pendingSaveWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                guard let self,
                      let snapshot = self.pendingSettings else {
                    return
                }
                self.pendingSettings = nil
                self.pendingSaveWorkItem = nil
                let succeeded = self.writeSettings(snapshot)
                if succeeded {
                    self.stateLock.withLock { self.storedLoadProblem = nil }
                }
                onCompletion?(succeeded)
            }
            self.pendingSaveWorkItem = workItem
            self.saveQueue.asyncAfter(deadline: .now() + max(0, delay), execute: workItem)
        }
    }

    @discardableResult
    func flush() -> Bool {
        let result = saveQueue.sync { () -> (wrote: Bool, succeeded: Bool) in
            pendingSaveWorkItem?.cancel()
            pendingSaveWorkItem = nil
            guard let snapshot = pendingSettings else {
                return (false, true)
            }
            pendingSettings = nil
            return (true, writeSettings(snapshot))
        }
        if result.wrote && result.succeeded {
            stateLock.withLock { storedLoadProblem = nil }
        }
        return result.succeeded
    }

    private func writeSettings(_ settings: AppSettings) -> Bool {
        do {
            let data = try Self.prettyJSONEncoder().encode(settings)
            guard data.count <= Int(Self.maximumFileBytes) else {
                throw SettingsFileError.fileTooLarge
            }
            guard !stateLock.withLock({ mustKeepDamagedFile }) ||
                    !FileManager.default.fileExists(atPath: url.path) else {
                throw SettingsFileError.damagedFileNotCopied
            }
            try SecureLocalStorage.write(data, to: url)
            return true
        } catch {
            desktopCollectionsDebugLog("could not save settings error=\(error.localizedDescription)", category: "Storage")
            return false
        }
    }

    private func keepDamagedFile(reason: String) {
        var problem = "settings.json could not be read (\(reason)), so the defaults are in use. "
        do {
            try SecureLocalStorage.copyDamagedFile(at: url)
            problem += "The old file was kept as \(SecureLocalStorage.damagedCopyURL(of: url).lastPathComponent)."
        } catch {
            // The damaged file is the only copy of the user's data, so nothing may replace it.
            stateLock.withLock { mustKeepDamagedFile = true }
            problem += "It could not be backed up, so changes are not saved until you repair or remove it."
        }
        stateLock.withLock { storedLoadProblem = problem }
    }

    /// Lets go of a damaged file and its copy, for a factory reset.
    func discardDamagedFile() {
        stateLock.withLock { mustKeepDamagedFile = false }
        try? SecureLocalStorage.removeDamagedCopy(of: url)
    }

    private static func defaultURL() -> URL {
        AppPaths.support.appendingPathComponent("settings.json")
    }

    private static func prettyJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static func prepareLoadedSettings(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        normalize(&settings, displays: displays)
        ensureShortcuts(&settings)
        if settings.linkRoutingUseAnyAssignedBrowserFallback == nil {
            settings.linkRoutingUseAnyAssignedBrowserFallback = true
        }
        if settings.codeLinkRoutingEnabled == nil {
            settings.codeLinkRoutingEnabled = true
        }
        if settings.sanitizeIncomingAppLinks == nil {
            settings.sanitizeIncomingAppLinks = true
        }
        if settings.automaticallyManageSpacesForCollections == nil {
            settings.automaticallyManageSpacesForCollections = true
        }
        if settings.switcherConnectQuickAccessDuplicates == nil {
            settings.switcherConnectQuickAccessDuplicates = true
        }
        if settings.switcherFitIconSizesToAvailableSpace == nil {
            settings.switcherFitIconSizesToAvailableSpace = true
        }
        settings.switcherUsageIconSizeRange =
            (settings.switcherUsageIconSizeRange ?? .defaultUsage).normalized(for: .usage)
        settings.switcherFitToSpaceIconSizeRange =
            (settings.switcherFitToSpaceIconSizeRange ?? .defaultFitToSpace).normalized(for: .fitToSpace)
        if settings.switcherUsageTrackingEnabled == nil {
            settings.switcherUsageTrackingEnabled = settings.switcherAdaptiveAppSizing ?? true
        }
        if settings.switcherSearchAllCollections == nil {
            settings.switcherSearchAllCollections = true
        }
    }

    private static func normalize(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        // Collections are looked up by ID everywhere, and a hand-edited file may repeat one.
        var knownIDs: Set<UUID> = []
        for index in settings.configurations.indices
            where !knownIDs.insert(settings.configurations[index].id).inserted {
            settings.configurations[index].id = UUID()
        }

        let collectionCount = max(settings.configurations.count, Self.defaultCollectionCount(displays: displays))
        for index in settings.configurations.indices {
            for (displayIndex, display) in displays.enumerated() {
                if settings.configurations[index].assignments[display.id] == nil {
                    settings.configurations[index].assignments[display.id] = Self.defaultDesktopNumber(
                        displayIndex: displayIndex,
                        collectionIndex: index,
                        collectionCount: collectionCount
                    )
                }
            }
        }

        if settings.selectedConfigurationID == nil ||
            !settings.configurations.contains(where: { $0.id == settings.selectedConfigurationID }) {
            settings.selectedConfigurationID = settings.configurations.first?.id
        }
    }

    private static func ensureShortcuts(_ settings: inout AppSettings) {
        if settings.previousShortcut == nil {
            settings.previousShortcut = .defaultPrevious
        }
        if settings.nextShortcut == nil {
            settings.nextShortcut = .defaultNext
        }
        if settings.showShortcut == nil {
            settings.showShortcut = .defaultShow
        }
        if settings.restoreShortcut == nil {
            settings.restoreShortcut = .defaultRestore
        }
        if settings.windowSwitcherShortcut == nil {
            settings.windowSwitcherShortcut = .defaultWindowSwitcher
        }
        disableConflictingShortcuts(&settings)
    }

    private static func disableConflictingShortcuts(_ settings: inout AppSettings) {
        var disabled = Set(settings.disabledShortcuts ?? [])
        var retained: [KeyboardShortcut] = []
        for kind in ShortcutKind.allCases where !disabled.contains(kind) {
            guard let shortcut = shortcut(for: kind, settings: settings) else {
                continue
            }
            if DirectCollectionShortcutPolicy.reserves(shortcut) ||
                retained.contains(where: { $0.conflicts(with: shortcut) }) {
                disabled.insert(kind)
            } else {
                retained.append(shortcut)
            }
        }
        settings.disabledShortcuts = disabled.isEmpty ? nil : ShortcutKind.allCases.filter(disabled.contains)
    }

    private static func shortcut(for kind: ShortcutKind, settings: AppSettings) -> KeyboardShortcut? {
        switch kind {
        case .previous: settings.previousShortcut
        case .next: settings.nextShortcut
        case .show: settings.showShortcut
        case .restore: settings.restoreShortcut
        case .windowSwitcher: settings.windowSwitcherShortcut
        }
    }

    static func defaultConfigurations(displays: [DisplayInfo]) -> [DesktopConfiguration] {
        let collectionCount = defaultCollectionCount(displays: displays)
        return (0..<collectionCount).map { collectionIndex in
            DesktopConfiguration(
                id: UUID(),
                name: "Collection \(collectionIndex + 1)",
                assignments: defaultAssignments(
                    displays: displays,
                    collectionIndex: collectionIndex,
                    collectionCount: collectionCount
                )
            )
        }
    }

    static func defaultCollectionCount(displays: [DisplayInfo]) -> Int {
        let displayCount = max(displays.count, 1)
        return max(1, 9 / displayCount)
    }

    static func defaultAssignments(displays: [DisplayInfo], collectionIndex: Int, collectionCount: Int) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: displays.enumerated().map { displayIndex, display in
            (
                display.id,
                defaultDesktopNumber(
                    displayIndex: displayIndex,
                    collectionIndex: collectionIndex,
                    collectionCount: collectionCount
                )
            )
        })
    }

    static func defaultDesktopNumber(displayIndex: Int, collectionIndex: Int, collectionCount: Int) -> Int {
        displayIndex * collectionCount + collectionIndex + 1
    }
}

private enum SettingsFileError: LocalizedError {
    case emptyConfigurations
    case fileTooLarge
    case damagedFileNotCopied

    var errorDescription: String? {
        switch self {
        case .damagedFileNotCopied:
            "The damaged settings file has no backup yet."
        case .emptyConfigurations:
            "The settings file contains no desktop collections."
        case .fileTooLarge:
            "The settings file exceeds its size limit."
        }
    }
}
