import AppKit

/// Stands in for a browser or an editor in the link tests. It writes every address that it gets into a
/// file next to its bundle.
final class TestApp: NSObject, NSApplicationDelegate {
    private let log = Bundle.main.bundleURL.deletingPathExtension().appendingPathExtension("log")

    /// A test that crashes only gets its files removed, so end without them.
    func applicationDidFinishLaunching(_ notification: Notification) {
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            if !FileManager.default.fileExists(atPath: Bundle.main.bundlePath) {
                exit(EXIT_SUCCESS)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            // A web page on the disk is of no use to a browser that may not read it.
            let isReadable = !url.isFileURL || (try? Data(contentsOf: url)) != nil
            append(isReadable ? url.absoluteString : "not readable: \(url.absoluteString)")
        }
    }

    private func append(_ line: String) {
        guard let file = try? FileHandle(forWritingTo: log) else {
            try? Data("\(line)\n".utf8).write(to: log)
            return
        }
        _ = try? file.seekToEnd()
        try? file.write(contentsOf: Data("\(line)\n".utf8))
        try? file.close()
    }
}

let testApp = TestApp()
NSApplication.shared.delegate = testApp
// Only apps with a Dock icon count as running, as in the switcher.
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
