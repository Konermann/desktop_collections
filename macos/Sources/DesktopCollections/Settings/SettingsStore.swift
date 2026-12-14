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
    private var _lastLoadErrorDescription: String?

    var lastLoadErrorDescription: String? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _lastLoadErrorDescription
    }

    private func setLastLoadErrorDescription(_ value: String?) {
        stateLock.lock()
        _lastLoadErrorDescription = value
        stateLock.unlock()
    }

    var settingsURL: URL {
        url
    }

    init(url: URL? = nil) {
        self.url = url ?? Self.defaultURL()
    }

    func load(displays: [DisplayInfo]) -> AppSettings {
        setLastLoadErrorDescription(nil)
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
                setLastLoadErrorDescription(error.localizedDescription)
                preserveInvalidSettings(error: error)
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
            NSLog("Desktop Collections could not secure the settings location: \(error.localizedDescription)")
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
            setLastLoadErrorDescription(nil)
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
                    self.setLastLoadErrorDescription(nil)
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
            setLastLoadErrorDescription(nil)
        }
        return result.succeeded
    }

    private func writeSettings(_ settings: AppSettings) -> Bool {
        do {
            let data = try Self.prettyJSONEncoder().encode(settings)
            guard data.count <= Int(Self.maximumFileBytes) else {
                throw SettingsFileError.fileTooLarge
            }
            try SecureLocalStorage.write(data, to: url)
            return true
        } catch {
            NSLog("Desktop Collections could not save settings: \(error.localizedDescription)")
            return false
        }
    }

    private func preserveInvalidSettings(error: Error) {
        let recoveryURL = url.deletingLastPathComponent().appendingPathComponent("settings.invalid.json")
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
            if size > Self.maximumFileBytes {
                try moveInvalidSettings(to: recoveryURL)
                NSLog(
                    "Desktop Collections settings were invalid and moved to \(recoveryURL.path): \(error.localizedDescription)"
                )
                return
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: Int(Self.maximumFileBytes)) ?? Data()
            try SecureLocalStorage.write(data, to: recoveryURL)
            NSLog(
                "Desktop Collections settings were invalid and preserved at \(recoveryURL.path): \(error.localizedDescription)"
            )
        } catch let preservationError {
            NSLog(
                "Desktop Collections settings were invalid (\(error.localizedDescription)) and could not be preserved: " +
                    preservationError.localizedDescription
            )
        }
    }

    private func moveInvalidSettings(to recoveryURL: URL) throws {
        let fileManager = FileManager.default
        try SecureLocalStorage.prepareDirectory(recoveryURL.deletingLastPathComponent())
        if fileManager.fileExists(atPath: recoveryURL.path) {
            try fileManager.removeItem(at: recoveryURL)
        }
        try fileManager.moveItem(at: url, to: recoveryURL)
        try SecureLocalStorage.hardenFile(at: recoveryURL)
    }

    private static func defaultURL() -> URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Desktop Collections", isDirectory: true)
            .appendingPathComponent("settings.json")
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

    var errorDescription: String? {
        switch self {
        case .emptyConfigurations:
            "The settings file contains no desktop collections."
        case .fileTooLarge:
            "The settings file exceeds its size limit."
        }
    }
}
