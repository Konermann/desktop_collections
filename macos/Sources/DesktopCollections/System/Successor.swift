import Foundation

/// The copy of the app that starts as soon as this one has ended.
enum Successor {
    /// - Parameter inBackground: Leaves the active app in front.
    static func open(_ bundle: URL, inBackground: Bool = false, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // macOS can take a moment to notice that this one has ended. Without -n, it would look for it and fail.
        process.arguments = [
            "-c",
            """
            trap '' HUP
            pid="$1"
            attempts=0
            while kill -0 "$pid" 2>/dev/null && [ "$attempts" -lt 100 ]; do
                sleep 0.05
                attempts=$((attempts + 1))
            done
            shift
            exec /usr/bin/open -n "$@"
            """,
            "desktop-collections-restart",
            String(ProcessInfo.processInfo.processIdentifier)
        ] + (inBackground ? ["-g"] : []) + [bundle.path, "--args"] + arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}
