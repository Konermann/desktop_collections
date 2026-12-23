import AppKit
import Foundation

struct RoutedApplicationResolution {
    var reference: RoutedApplicationReference
    var launchURL: URL
    var isParallShortcut: Bool = false

    var key: String {
        launchURL.standardizedFileURL.path.lowercased()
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
              !isDesktopCollections(launchURL) else {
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

        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let parallBundleIDs = Set(shortcuts.map(\.bundleID))
        let parallBundlePaths = Set(shortcuts.map(\.bundlePath))
        let nativeRecords = records.filter { record in
            !parallBundleIDs.contains(record.id) &&
                record.iconPathOverride.map { !parallBundlePaths.contains($0) } ?? true
        }
        if let record = app.switcherCoordinator.appIdentityLookupController.switcherRunningRecord(
            forStoredID: resolution.reference.id,
            runningRecords: nativeRecords
        ) {
            return record.application
        }
        return nil
    }

    func hasSiblingProcessSharingBundleURL(for resolution: RoutedApplicationResolution) -> Bool {
        guard !resolution.isParallShortcut else {
            return false
        }
        let targetPath = resolution.launchURL.standardizedFileURL.path
        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let parallBundleIDs = Set(shortcuts.map(\.bundleID))
        let parallBundlePaths = Set(shortcuts.map(\.bundlePath))
        let records = app.switcherCoordinator.discoveryController
            .switcherRunningAppRecords(includeBlocked: true)
        return records.contains { record in
            !record.application.isTerminated &&
                (parallBundleIDs.contains(record.id) ||
                    record.iconPathOverride.map { parallBundlePaths.contains($0) } == true) &&
                record.application.bundleURL?.standardizedFileURL.path == targetPath
        }
    }

    func declaredURLSchemes(for resolution: RoutedApplicationResolution) -> Set<String> {
        var bundles = [Bundle(url: resolution.launchURL)].compactMap { $0 }
        if let shortcut = exactParallShortcut(
            for: resolution.reference,
            launchURL: resolution.launchURL
        ),
           let targetURL = NSWorkspace.shared.urlForApplication(
               withBundleIdentifier: shortcut.targetBundleID
           ),
           let targetBundle = Bundle(url: targetURL) {
            bundles.append(targetBundle)
        }

        return Set(bundles.flatMap(Self.declaredURLSchemes))
    }

    func isDesktopCollections(_ applicationURL: URL) -> Bool {
        let applicationURL = applicationURL.standardizedFileURL
        return applicationURL.path == Bundle.main.bundleURL.standardizedFileURL.path ||
            Bundle(url: applicationURL)?.bundleIdentifier == Bundle.main.bundleIdentifier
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

    private func exactParallShortcut(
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
