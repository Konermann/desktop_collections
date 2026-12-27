import AppKit
import ObjectiveC

/// What stays the same while an app runs. After every event, the first question about an app makes macOS fetch
/// everything about it again, which takes about 0.1 ms. So this is only read once for each app.
final class RunningApplicationFacts {
    let processID: pid_t
    let bundleURL: URL?
    let bundlePath: String?
    /// "Safari" for "Safari.app".
    let bundleName: String?
    let bundleIdentifier: String?
    let executableURL: URL?
    let executablePath: String?
    let localizedName: String?

    fileprivate init(_ application: NSRunningApplication) {
        processID = application.processIdentifier
        bundleURL = application.bundleURL
        bundlePath = bundleURL.map(\.standardizedFileURL.path)?.nilIfEmpty
        bundleName = bundleURL?.deletingPathExtension().lastPathComponent
        bundleIdentifier = application.bundleIdentifier?.nilIfEmpty
        executableURL = application.executableURL
        executablePath = executableURL?.path.nilIfEmpty
        localizedName = application.localizedName?.nilIfEmpty
    }
}

extension NSRunningApplication {
    private static var factsKey: UInt8 = 0

    var facts: RunningApplicationFacts {
        if let facts = objc_getAssociatedObject(self, &Self.factsKey) as? RunningApplicationFacts {
            return facts
        }
        let facts = RunningApplicationFacts(self)
        // An app that has just started may not be known completely yet.
        if facts.bundlePath != nil || facts.executablePath != nil {
            objc_setAssociatedObject(self, &Self.factsKey, facts, .OBJC_ASSOCIATION_RETAIN)
        }
        return facts
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
