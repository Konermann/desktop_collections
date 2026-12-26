import AppKit
import CoreServices

/// Which apps open which links on this Mac. Tests replace it, so that they never change it.
struct LinkTypeRegistry {
    var ownApplication: URL
    var defaultApplication: (_ scheme: String) -> URL?
    /// Everything that is installed for these links.
    var applications: (_ scheme: String) -> [URL]
    var register: (_ application: URL) -> Void
    var setDefaultApplication: (
        _ application: URL, _ scheme: String, _ completion: @escaping (Error?) -> Void
    ) -> Void
    /// macOS needs a moment until its answers are up to date.
    var settlingTime: TimeInterval = 0.2

    static let system = LinkTypeRegistry(
        ownApplication: Bundle.main.bundleURL,
        defaultApplication: { scheme in
            sampleLink(scheme).flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
        },
        applications: { scheme in
            sampleLink(scheme).map { NSWorkspace.shared.urlsForApplications(toOpen: $0) } ?? []
        },
        register: { application in
            let status = LSRegisterURL(application.standardizedFileURL as CFURL, true)
            if status != noErr {
                desktopCollectionsDebugLog(
                    "Launch Services registration failed path=\(application.path) status=\(status)",
                    category: "Links"
                )
            }
        },
        setDefaultApplication: { application, scheme, completion in
            NSWorkspace.shared.setDefaultApplication(
                at: application,
                toOpenURLsWithScheme: scheme,
                completion: completion
            )
        }
    )

    private static func sampleLink(_ scheme: String) -> URL? {
        URL(string: "\(scheme)://desktopcollections.invalid")
    }
}
