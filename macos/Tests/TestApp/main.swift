import AppKit

let logVariable = "TEST_APP_LOG"
let ownLog = Bundle.main.bundleURL.deletingPathExtension().appendingPathExtension("log")

/// Stands in for a browser or an editor in the link tests. It writes every address that it gets into a
/// file next to its bundle.
final class TestApp: NSObject, NSApplicationDelegate {
    private let log = ProcessInfo.processInfo.environment[logVariable].map(URL.init(fileURLWithPath:)) ?? ownLog
    /// Like a password manager, which shows a window only if somebody opens it a second time.
    private let hidesInMenuBar = Bundle.main.object(forInfoDictionaryKey: "HidesInMenuBar") != nil
    private lazy var window = NSWindow(
        contentRect: NSRect(x: 200, y: 200, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        // As browsers do.
        CommandLine.arguments.filter { $0.contains("://") }.forEach(append)
        if hidesInMenuBar {
            append("started")
            showWindow(for: 0.4)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                NSApplication.shared.setActivationPolicy(.accessory)
            }
        }
        // A test that crashes only gets its files removed, so end without them.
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

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if hidesInMenuBar {
            append("opened again")
            showWindow(for: 2)
        }
        return false
    }

    private func showWindow(for duration: TimeInterval) {
        // While the display sleeps, macOS never ends an animation, and the window would seem to stay.
        window.animationBehavior = .none
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [window] in window.orderOut(nil) }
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

if CommandLine.arguments.contains("--quit") {
    // One of the many helpers that come and go while people work.
    NSApplication.shared.setActivationPolicy(.accessory)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { exit(EXIT_SUCCESS) }
    NSApplication.shared.run()
}

if let original = Bundle.main.object(forInfoDictionaryKey: "ParallExecutable") as? String {
    // The app of a copy made with Parall only starts the original, with other data.
    let copy = Process()
    copy.executableURL = URL(fileURLWithPath: original)
    copy.arguments = Array(CommandLine.arguments.dropFirst())
    copy.environment = ProcessInfo.processInfo.environment.merging([logVariable: ownLog.path]) { $1 }
    try copy.run()
    copy.waitUntilExit()
    exit(EXIT_SUCCESS)
}

let testApp = TestApp()
NSApplication.shared.delegate = testApp
// Only apps with a Dock icon count as running, as in the switcher. Chrome also runs without one, for its web apps.
NSApplication.shared.setActivationPolicy(CommandLine.arguments.contains("--without-window") ? .prohibited : .regular)
NSApplication.shared.run()
