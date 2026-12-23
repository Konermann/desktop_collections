import AppKit
import Foundation

struct LinkBrowserResolution {
    var reference: LinkBrowserReference
    var family: String
    var source: LinkBrowserCandidateSource
    var launchURL: URL
    var isParallShortcut: Bool = false

    var key: String {
        launchURL.standardizedFileURL.path.lowercased()
    }

    var policyCandidate: LinkBrowserCandidate {
        LinkBrowserCandidate(reference: reference, family: family, source: source)
    }
}

final class LinkBrowserResolver {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func preferredBrowser(for configuration: DesktopConfiguration) -> LinkBrowserResolution? {
        if let explicit = configuration.preferredBrowser,
           let resolution = resolve(explicit, source: .assignedCollection) {
            return resolution
        }

        return automaticBrowser(for: configuration)
    }

    func automaticBrowser(for configuration: DesktopConfiguration) -> LinkBrowserResolution? {
        let candidates = automaticCandidates(for: configuration)
        let preferredFamily = app.settings.linkRoutingPreferredBrowserFamily ?? baselineBrowser()?.family
        guard let selected = LinkRoutingPolicy.preferredCandidate(
            from: candidates.map(\.policyCandidate),
            preferredFamily: preferredFamily,
            useAnyAssignedBrowserFallback: app.settings.linkRoutingUseAnyAssignedBrowserFallback ?? true
        ) else {
            return nil
        }

        return candidates.first { candidate in
            candidate.reference == selected.reference &&
                candidate.family == selected.family &&
                candidate.source == selected.source
        }
    }

    func availableBrowsers(for configuration: DesktopConfiguration) -> [LinkBrowserResolution] {
        var candidates = automaticCandidates(for: configuration)
        candidates.append(contentsOf: installedBrowsers())
        for entries in (app.settings.switcherCollectionApps ?? [:]).values {
            candidates.append(contentsOf: entries.compactMap {
                resolve($0, source: .available)
            })
        }
        for explicit in app.settings.configurations.compactMap(\.preferredBrowser) {
            if let resolution = resolve(explicit, source: .available) {
                candidates.append(resolution)
            }
        }

        return deduplicated(candidates).sorted {
            $0.reference.name.localizedStandardCompare($1.reference.name) == .orderedAscending
        }
    }

    func availableBrowserFamilies() -> [String] {
        var browsers = installedBrowsers()
        for entries in (app.settings.switcherCollectionApps ?? [:]).values {
            browsers.append(contentsOf: entries.compactMap {
                resolve($0, source: .available)
            })
        }
        for configuration in app.settings.configurations {
            if let explicit = configuration.preferredBrowser,
               let browser = resolve(explicit, source: .available) {
                browsers.append(browser)
            }
        }
        if let baseline = baselineBrowser() {
            browsers.append(baseline)
        }
        return Array(Set(browsers.map(\.family))).sorted {
            BrowserFamilyClassifier.displayName(for: $0).localizedStandardCompare(
                BrowserFamilyClassifier.displayName(for: $1)
            ) == .orderedAscending
        }
    }

    func baselineBrowser() -> LinkBrowserResolution? {
        if let current = currentSystemBrowser(), !isDesktopCollections(current.launchURL) {
            return current
        }
        if let stored = app.settings.linkRoutingFallbackBrowser,
           let resolution = resolve(stored, source: .fallback) {
            return resolution
        }
        if let safariURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") {
            return resolve(reference(for: safariURL), source: .fallback)
        }
        return nil
    }

    func currentSystemBrowser() -> LinkBrowserResolution? {
        guard let sampleURL = URL(string: "https://desktopcollections.invalid"),
              let applicationURL = NSWorkspace.shared.urlForApplication(toOpen: sampleURL) else {
            return nil
        }
        return resolve(reference(for: applicationURL), source: .fallback)
    }

    func reference(for applicationURL: URL) -> LinkBrowserReference {
        let standardizedURL = applicationURL.standardizedFileURL
        let bundle = Bundle(url: standardizedURL)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ??
            (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String) ??
            standardizedURL.deletingPathExtension().lastPathComponent
        return LinkBrowserReference(
            id: bundle?.bundleIdentifier ?? standardizedURL.path,
            name: name,
            bundlePath: standardizedURL.path
        )
    }

    func resolve(
        _ knownApp: SwitcherKnownApp,
        source: LinkBrowserCandidateSource
    ) -> LinkBrowserResolution? {
        guard let launchURL = app.switcherCoordinator.appIdentityLookupController.switcherLaunchURL(
            for: knownApp
        ) else {
            return nil
        }
        return resolve(
            LinkBrowserReference(
                id: RoutedApplicationPathPolicy.canonicalReferenceID(
                    for: launchURL,
                    fallbackID: knownApp.id
                ),
                name: knownApp.name,
                bundlePath: launchURL.path
            ),
            source: source
        )
    }

    func resolve(
        _ reference: LinkBrowserReference,
        source: LinkBrowserCandidateSource
    ) -> LinkBrowserResolution? {
        let launchURL = launchURL(for: reference)
        guard let launchURL, !isDesktopCollections(launchURL) else {
            return nil
        }

        let bundle = Bundle(url: launchURL)
        let shortcut = exactParallShortcut(for: reference, launchURL: launchURL)
        let targetBundle = shortcut.flatMap {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.targetBundleID).flatMap {
                Bundle(url: $0)
            }
        }
        let identifiers = [shortcut?.targetBundleID, bundle?.bundleIdentifier, reference.id].compactMap { $0 }
        let isStandaloneWebApp = isStandaloneWebApp(bundle) || isStandaloneWebApp(targetBundle)
        guard BrowserApplicationClassifier.isBrowserCandidate(
            isStandaloneWebApp: isStandaloneWebApp,
            supportsWebLinks: supportsWebLinks(bundle),
            targetSupportsWebLinks: supportsWebLinks(targetBundle)
        ) else {
            return nil
        }
        guard let family = BrowserFamilyClassifier.family(identifiers: identifiers, name: reference.name) else {
            return nil
        }

        var stableReference = reference
        stableReference.bundlePath = launchURL.standardizedFileURL.path
        return LinkBrowserResolution(
            reference: stableReference,
            family: family,
            source: source,
            launchURL: launchURL.standardizedFileURL,
            isParallShortcut: shortcut != nil
        )
    }

    func runningApplication(for browser: LinkBrowserResolution) -> NSRunningApplication? {
        app.switcherCoordinator.discoveryController.findRunningApplication { records in
            runningApplication(for: browser, in: records)
        }
    }

    private func runningApplication(
        for browser: LinkBrowserResolution,
        in records: [SwitcherRunningAppRecord]
    ) -> NSRunningApplication? {
        if let shortcut = exactParallShortcut(
            for: browser.reference,
            launchURL: browser.launchURL
        ) {
            let exactMatches = records.filter { record in
                guard !record.application.isTerminated else {
                    return false
                }
                return record.id == shortcut.bundleID ||
                    record.iconPathOverride == shortcut.bundlePath ||
                    record.aliases.contains(shortcut.bundleID) ||
                    record.aliases.contains(shortcut.bundlePath)
            }
            return exactMatches.sorted { lhs, rhs in
                if lhs.application.isActive != rhs.application.isActive {
                    return lhs.application.isActive
                }
                if lhs.application.isFinishedLaunching != rhs.application.isFinishedLaunching {
                    return lhs.application.isFinishedLaunching
                }
                return lhs.application.processIdentifier < rhs.application.processIdentifier
            }.first?.application
        }

        // Prevent native browsers (e.g. Firefox.app) from accidentally matching a running
        // Parall shortcut process (e.g. Firefox 2) whose aliases include the target bundle ID.
        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let parallBundleIDs = Set(shortcuts.map(\.bundleID))
        let parallBundlePaths = Set(shortcuts.map(\.bundlePath))
        let nativeRecords = records.filter { record in
            !parallBundleIDs.contains(record.id) &&
                record.iconPathOverride.map { !parallBundlePaths.contains($0) } ?? true
        }
        if let record = app.switcherCoordinator.appIdentityLookupController.switcherRunningRecord(
            forStoredID: browser.reference.id,
            runningRecords: nativeRecords
        ) {
            return record.application
        }
        return nil
    }

    func hasSiblingProcessSharingBundleURL(for browser: LinkBrowserResolution) -> Bool {
        guard !browser.isParallShortcut else {
            return false
        }
        let targetPath = browser.launchURL.standardizedFileURL.path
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

    func isDesktopCollections(_ applicationURL: URL) -> Bool {
        isCurrentDesktopCollections(applicationURL)
    }

    func isCurrentDesktopCollections(_ applicationURL: URL) -> Bool {
        let candidateURL = applicationURL.standardizedFileURL
        if candidateURL.path == Bundle.main.bundleURL.standardizedFileURL.path {
            return true
        }
        return Bundle(url: candidateURL)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    private func automaticCandidates(for configuration: DesktopConfiguration) -> [LinkBrowserResolution] {
        let collectionApps = app.settings.switcherCollectionApps ?? [:]
        var candidates = (collectionApps[configuration.id.uuidString] ?? []).compactMap {
            resolve($0, source: .assignedCollection)
        }
        if let baseline = baselineBrowser() {
            candidates.append(baseline)
        }
        candidates.append(contentsOf: installedBrowsers())
        return deduplicated(candidates)
    }

    private func installedBrowsers() -> [LinkBrowserResolution] {
        let systemURLs = URL(string: "https://desktopcollections.invalid").map {
            NSWorkspace.shared.urlsForApplications(toOpen: $0)
        } ?? []
        var references = systemURLs.map(reference(for:))
        references.append(contentsOf: app.switcherCoordinator.appIdentityCacheController.parallShortcutApps().map {
            LinkBrowserReference(id: $0.bundleID, name: $0.displayName, bundlePath: $0.bundlePath)
        })
        return references.compactMap { resolve($0, source: .available) }
    }

    private func launchURL(for reference: LinkBrowserReference) -> URL? {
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
                "ignored stale browser path=\(storedURL.path) expectedID=\(reference.id)",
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
        for reference: LinkBrowserReference,
        launchURL: URL
    ) -> ParallShortcutApp? {
        let path = launchURL.standardizedFileURL.path
        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let pathMatches = shortcuts.filter { $0.bundlePath == path }
        if pathMatches.count == 1 {
            return pathMatches[0]
        }
        let identifierMatches = shortcuts.filter { $0.bundleID == reference.id }
        return identifierMatches.count == 1 ? identifierMatches[0] : nil
    }

    private func supportsWebLinks(_ bundle: Bundle?) -> Bool {
        guard let urlTypes = bundle?.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] else {
            return false
        }
        return urlTypes.contains { urlType in
            guard let schemes = urlType["CFBundleURLSchemes"] as? [String] else {
                return false
            }
            return schemes.contains { scheme in
                scheme.caseInsensitiveCompare("http") == .orderedSame ||
                    scheme.caseInsensitiveCompare("https") == .orderedSame
            }
        }
    }

    private func isStandaloneWebApp(_ bundle: Bundle?) -> Bool {
        BrowserApplicationClassifier.isStandaloneWebApp(
            bundleIdentifier: bundle?.bundleIdentifier,
            infoKeys: Set(bundle?.infoDictionary?.keys.map { $0 } ?? [])
        )
    }

    private func deduplicated(_ candidates: [LinkBrowserResolution]) -> [LinkBrowserResolution] {
        var byKey: [String: LinkBrowserResolution] = [:]
        for candidate in candidates {
            if let existing = byKey[candidate.key], existing.source.rawValue >= candidate.source.rawValue {
                continue
            }
            byKey[candidate.key] = candidate
        }
        return Array(byKey.values)
    }
}
