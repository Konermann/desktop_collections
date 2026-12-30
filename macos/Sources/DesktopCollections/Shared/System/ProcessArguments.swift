import Foundation

/// How a program was started, like "ps -E" but without starting it. Nil for programs of other users.
struct ProcessArguments {
    let arguments: [String]
    /// The program, its arguments and its environment with spaces in between.
    let line: String

    init?(processID: pid_t) {
        var name = [CTL_KERN, KERN_PROCARGS2, processID]
        var size = 0
        guard sysctl(&name, UInt32(name.count), nil, &size, nil, 0) == 0 else {
            return nil
        }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, UInt32(name.count), &bytes, &size, nil, 0) == 0 else {
            return nil
        }
        // The number of arguments, the path of the program, the arguments and the environment. Zeros separate the texts.
        let numberSize = MemoryLayout<Int32>.size
        guard size > numberSize else {
            return nil
        }
        let count = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        let texts = bytes.prefix(size)
            .dropFirst(numberSize)
            .split(separator: 0)
            .map { String(decoding: $0, as: UTF8.self) }
        arguments = Array(texts.dropFirst().prefix(Int(count)))
        line = texts.joined(separator: " ")
    }

    /// Whether this is a browser or an editor with data of its own, or one that a tool controls without a window.
    var hasOwnData: Bool {
        Self.choosesOwnData(arguments)
    }

    /// Whether a tool controls it without a window.
    var isHeadless: Bool {
        Self.contain(Self.headlessOptions, in: arguments)
    }

    static func choosesOwnData(_ arguments: [String]) -> Bool {
        contain(ownDataOptions + headlessOptions, in: arguments)
    }

    private static func contain(_ options: [String], in arguments: [String]) -> Bool {
        arguments.contains { argument in
            options.contains { argument == $0 || argument.hasPrefix("\($0)=") }
        }
    }

    private static let headlessOptions = ["--headless", "-headless"]
    private static let ownDataOptions = ["--user-data-dir", "--profile", "-profile", "-P", "--no-remote", "-no-remote"]
}
