import AppKit

/// Stands in for a running app, so the switcher can be drawn without launching anything.
final class DemoApplication: NSRunningApplication, @unchecked Sendable {
    private let demoProcessIdentifier: pid_t
    private let demoBundleURL: URL
    private let demoName: String

    init(processIdentifier: pid_t, bundleURL: URL, name: String) {
        demoProcessIdentifier = processIdentifier
        demoBundleURL = bundleURL
        demoName = name
        super.init()
    }

    override var processIdentifier: pid_t { demoProcessIdentifier }
    override var bundleURL: URL? { demoBundleURL }
    override var bundleIdentifier: String? { Bundle(url: demoBundleURL)?.bundleIdentifier }
    override var executableURL: URL? { nil }
    override var localizedName: String? { demoName }
    override var isTerminated: Bool { false }
    override var activationPolicy: NSApplication.ActivationPolicy { .regular }
    // Without a real process, macOS takes all of them for the same app.
    override var hash: Int { ObjectIdentifier(self).hashValue }
    override func isEqual(_ object: Any?) -> Bool { object as AnyObject? === self }
    // AppKit cannot watch an app that does not really run.
    override func addObserver(
        _ observer: NSObject, forKeyPath keyPath: String, options: NSKeyValueObservingOptions, context: UnsafeMutableRawPointer?
    ) {}
    override func removeObserver(_ observer: NSObject, forKeyPath keyPath: String, context: UnsafeMutableRawPointer?) {}
}
