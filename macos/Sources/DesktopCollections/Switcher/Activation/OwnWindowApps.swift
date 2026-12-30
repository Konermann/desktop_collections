import AppKit

/// Which apps get a window of their own in each collection: browsers and Finder, unless the user decides otherwise.
final class OwnWindowApps {
    /// The apps that the user has decided about, known by their identifiers and their places on the disk.
    private struct Choice {
        var entries: [SwitcherKnownApp] = []
        var ids: Set<String> = []
        var paths: Set<String> = []

        func contains(_ id: String, _ path: String?) -> Bool {
            ids.contains(id) || path.map(paths.contains) == true
        }
    }

    private unowned let app: AppCoordinator
    private var own = Choice()
    private var shared = Choice()

    init(app: AppCoordinator) {
        self.app = app
    }

    func contains(id: String, launchURL: URL?) -> Bool {
        update(&own, with: app.settings.switcherWindowPerCollectionApps ?? [])
        update(&shared, with: app.settings.switcherSharedWindowApps ?? [])
        let path = lookup.normalizedPath(launchURL)
        if own.contains(id, path) {
            return true
        }
        return !shared.contains(id, path) && isIncludedFromTheStart(id: id, launchURL: launchURL)
    }

    /// Without a choice of the user.
    func isIncludedFromTheStart(id: String, launchURL: URL?) -> Bool {
        let identityService = app.switcherCoordinator.appIdentityService
        guard let url = launchURL ?? (id.hasPrefix("/") ? URL(fileURLWithPath: id) : nil),
              let path = lookup.normalizedPath(url) else {
            return false
        }
        if let known = identityService.hasOwnWindowsByPath[path] {
            return known
        }
        let copy = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps().first { $0.bundlePath == path }
        let bundle = copy?.targetBundle ?? Bundle(url: url)
        let isIncluded = bundle?.bundleIdentifier == "com.apple.finder" ||
            BrowserApplicationClassifier.isBrowser(
                bundleIdentifier: bundle?.bundleIdentifier,
                info: bundle?.infoDictionary ?? [:]
            )
        identityService.hasOwnWindowsByPath[path] = isIncluded
        return isIncluded
    }

    private func update(_ choice: inout Choice, with entries: [SwitcherKnownApp]) {
        guard choice.entries != entries else {
            return
        }
        choice = Choice(
            entries: entries,
            ids: Set(entries.map(\.id)),
            paths: Set(entries.compactMap { lookup.normalizedPath(lookup.switcherLaunchURL(for: $0)) })
        )
    }

    private var lookup: SwitcherAppIdentityLookupController {
        app.switcherCoordinator.appIdentityLookupController
    }
}
