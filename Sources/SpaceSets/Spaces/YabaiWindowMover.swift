import Foundation

struct YabaiWindowMover {
    struct Result {
        let selector: String
        let output: String
    }

    static var executableURL: URL? {
        let candidates = [
            "/opt/homebrew/bin/yabai",
            "/usr/local/bin/yabai",
            "/usr/bin/yabai"
        ]
        return candidates
            .map(URL.init(fileURLWithPath:))
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func moveWindow(
        windowID: WindowID,
        targetSpaceID: SpaceID,
        targetDesktopNumber: Int?
    ) throws -> Result? {
        guard let executableURL else {
            return nil
        }

        var selectors = [String(targetSpaceID)]
        if let targetDesktopNumber {
            selectors.append(String(targetDesktopNumber))
        }
        selectors = selectors.reduce(into: [String]()) { result, selector in
            if !result.contains(selector) {
                result.append(selector)
            }
        }

        var failures: [String] = []
        for selector in selectors {
            do {
                let output = try runYabai(
                    executableURL: executableURL,
                    arguments: ["-m", "window", String(windowID), "--space", selector]
                )
                return Result(selector: selector, output: output)
            } catch {
                failures.append("selector=\(selector): \(error.localizedDescription)")
            }
        }

        throw SpaceSetsError.message("yabai move failed: \(failures.joined(separator: "; "))")
    }

    private static func runYabai(executableURL: URL, arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        try process.run()
        process.waitUntilExit()

        let output = String(
            data: outputPipe.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        ) ?? ""
        let error = String(
            data: errorPipe.fileHandleForReading.readDataToEndOfFile(),
            encoding: .utf8
        ) ?? ""
        let combined = [output, error]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        guard process.terminationStatus == 0 else {
            throw SpaceSetsError.message(combined.isEmpty ? "exit \(process.terminationStatus)" : combined)
        }

        return combined
    }
}
