import AppKit
import Foundation

struct RoutedApplicationResolution {
    var reference: RoutedApplicationReference
    var launchURL: URL
    var isParallShortcut: Bool = false
    /// Copies of browsers made with Parall get their links in another way than those of other apps.
    var isBrowser: Bool = false

    var key: String {
        RoutedApplicationPathPolicy.key(for: launchURL)
    }
}

final class RoutedApplicationResolver {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func reference(for applicationURL: URL) -> RoutedApplicationReference {
        let applicationURL = applicationURL.standardizedFileURL
        let bundle = Bundle(url: applicationURL)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ??
            (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String) ??
            applicationURL.deletingPathExtension().lastPathComponent
        return RoutedApplicationReference(
            id: bundle?.bundleIdentifier ?? applicationURL.path,
            name: name,
            bundlePath: applicationURL.path
        )
    }

    func resolve(_ reference: RoutedApplicationReference) -> RoutedApplicationResolution? {
        guard let launchURL = launchURL(for: reference),
              !RoutedApplicationPathPolicy.isDesktopCollections(launchURL) else {
            return nil
        }
        var reference = reference
        reference.bundlePath = launchURL.standardizedFileURL.path
        let isParall = exactParallShortcut(for: reference, launchURL: launchURL) != nil
        return RoutedApplicationResolution(
            reference: reference,
            launchURL: launchURL,
            isParallShortcut: isParall
        )
    }

    func resolve(_ app: SwitcherKnownApp) -> RoutedApplicationResolution? {
        guard let launchURL = self.app.switcherCoordinator.appIdentityLookupController
            .switcherLaunchURL(for: app) else {
            return nil
        }
        return resolve(
            RoutedApplicationReference(
                id: RoutedApplicationPathPolicy.canonicalReferenceID(
                    for: launchURL,
                    fallbackID: app.id
                ),
                name: app.name,
                bundlePath: launchURL.path
            )
        )
    }

    func runningApplication(for resolution: RoutedApplicationResolution) -> NSRunningApplication? {
        app.switcherCoordinator.discoveryController.findRunningApplication { records in
            runningApplication(for: resolution, in: records)
        }
    }

    private func runningApplication(
        for resolution: RoutedApplicationResolution,
        in records: [SwitcherRunningAppRecord]
    ) -> NSRunningApplication? {
        if let shortcut = exactParallShortcut(
            for: resolution.reference,
            launchURL: resolution.launchURL
        ) {
            return records.filter { record in
                !record.application.isTerminated && (
                    record.id == shortcut.bundleID ||
                        record.iconPathOverride == shortcut.bundlePath ||
                        record.aliases.contains(shortcut.bundleID) ||
                        record.aliases.contains(shortcut.bundlePath)
                )
            }.sorted { lhs, rhs in
                if lhs.application.isActive != rhs.application.isActive {
                    return lhs.application.isActive
                }
                if lhs.application.isFinishedLaunching != rhs.application.isFinishedLaunching {
                    return lhs.application.isFinishedLaunching
                }
                return lhs.application.processIdentifier < rhs.application.processIdentifier
            }.first?.application
        }

        let isParallCopy = parallCopyFilter()
        let nativeRecords = records.filter { record in
            !isParallCopy(record) && !Self.isAnotherInstallation(record.application, than: resolution.launchURL)
        }
        func onlyMatch(in records: [SwitcherRunningAppRecord]) -> NSRunningApplication? {
            app.switcherCoordinator.appIdentityLookupController.switcherRunningRecord(
                forStoredID: resolution.reference.id,
                runningRecords: records
            )?.application
        }
        // If the app is open twice, the one with other data is not meant.
        return onlyMatch(in: nativeRecords) ?? onlyMatch(in: nativeRecords.filter { !hasOwnData($0.application) })
    }

    /// Whether a copy of the app at this place runs, visible or not: made with Parall, or a browser with other data
    /// that a tool controls. macOS would show the copy, or hand it a link, instead of starting the app.
    func hasRunningCopy(of applicationURL: URL) -> Bool {
        processes(of: applicationURL).contains(where: isCopy)
    }

    /// The process of the app itself, visible or not. Chrome runs without a window for its web apps.
    func process(of applicationURL: URL) -> NSRunningApplication? {
        processes(of: applicationURL).first { !isCopy($0) }
    }

    private func processes(of applicationURL: URL) -> [NSRunningApplication] {
        // Safari really is in another folder than the one that everybody sees.
        let paths = [applicationURL.standardizedFileURL.path, applicationURL.resolvingSymlinksInPath().path]
        return app.switcherCoordinator.discoveryController.runningApplications.runningApplications().filter {
            !$0.isTerminated && $0.facts.bundlePath.map(paths.contains) == true
        }
    }

    private func isCopy(_ process: NSRunningApplication) -> Bool {
        let processID = process.facts.processID
        let lookup = app.switcherCoordinator.appIdentityLookupController
        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let identityLines = app.switcherCoordinator.discoveryDiagnosticsController.processIdentityLines(
            forProcessIDs: [processID],
            shortcuts: shortcuts
        )
        let shortcut = lookup.parallShortcut(
            for: process,
            stableID: lookup.switcherAppIdentifier(for: process) ?? "",
            shortcuts: shortcuts,
            sanitizedIdentityLine: identityLines[processID]
        )
        return shortcut != nil || hasOwnData(process)
    }

    private func hasOwnData(_ process: NSRunningApplication) -> Bool {
        ProcessArguments(processID: process.facts.processID)?.hasOwnData == true
    }

    private func parallCopyFilter() -> (SwitcherRunningAppRecord) -> Bool {
        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let bundleIDs = Set(shortcuts.map(\.bundleID))
        let bundlePaths = Set(shortcuts.map(\.bundlePath))
        return { record in
            bundleIDs.contains(record.id) || record.iconPathOverride.map(bundlePaths.contains) == true
        }
    }

    /// The same app can be installed twice, each with its own data. Both have the same identifier, so only
    /// the file on the disk tells them apart.
    private static func isAnotherInstallation(_ application: NSRunningApplication, than launchURL: URL) -> Bool {
        guard let bundleURL = application.bundleURL,
              !runsElsewherePaths.contains(where: bundleURL.path.contains),
              let runningFile = FileIdentity(bundleURL), let chosenFile = FileIdentity(launchURL) else {
            return false
        }
        return runningFile != chosenFile
    }

    /// Downloaded apps run from a temporary place until they are moved. Others start a newer version of
    /// themselves that they keep in the Library folder.
    private static let runsElsewherePaths = ["/AppTranslocation/", "/Library/Application Support/"]

    /// The same for all paths that lead to a file, for example through a symbolic link.
    private struct FileIdentity: Equatable {
        private let device: dev_t
        private let number: ino_t

        init?(_ url: URL) {
            var info = stat()
            guard stat(url.path, &info) == 0 else {
                return nil
            }
            device = info.st_dev
            number = info.st_ino
        }
    }

    func declaredURLSchemes(for resolution: RoutedApplicationResolution) -> Set<String> {
        let shortcut = exactParallShortcut(for: resolution.reference, launchURL: resolution.launchURL)
        let bundles = [Bundle(url: resolution.launchURL), shortcut?.targetBundle]
        return Set(bundles.compactMap { $0 }.flatMap(Self.declaredURLSchemes))
    }

    private func launchURL(for reference: RoutedApplicationReference) -> URL? {
        if let path = reference.bundlePath,
           FileManager.default.fileExists(atPath: path) {
            let storedURL = URL(fileURLWithPath: path).standardizedFileURL
            if RoutedApplicationPathPolicy.matches(
                referenceID: reference.id,
                applicationURL: storedURL
            ) {
                return storedURL
            }
            desktopCollectionsDebugLog(
                "ignored stale application path=\(storedURL.path) expectedID=\(reference.id)",
                category: "Links"
            )
        }
        guard let resolvedURL = app.switcherCoordinator.appIdentityLookupController.switcherLaunchURL(
            for: SwitcherKnownApp(id: reference.id, name: reference.name)
        ), RoutedApplicationPathPolicy.matches(
            referenceID: reference.id,
            applicationURL: resolvedURL
        ) else {
            return nil
        }
        return resolvedURL
    }

    func exactParallShortcut(
        for reference: RoutedApplicationReference,
        launchURL: URL
    ) -> ParallShortcutApp? {
        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let launchPath = launchURL.standardizedFileURL.path
        let pathMatches = shortcuts.filter { $0.bundlePath == launchPath }
        if pathMatches.count == 1 {
            return pathMatches[0]
        }
        let identifierMatches = shortcuts.filter { $0.bundleID == reference.id }
        return identifierMatches.count == 1 ? identifierMatches[0] : nil
    }

    private static func declaredURLSchemes(in bundle: Bundle) -> [String] {
        guard let urlTypes = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] else {
            return []
        }
        return urlTypes.flatMap { urlType in
            (urlType["CFBundleURLSchemes"] as? [String] ?? []).map { $0.lowercased() }
        }
    }
}
