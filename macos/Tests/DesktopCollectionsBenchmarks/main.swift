import AppKit

// Measures how long the switcher keeps you waiting. Run it through macos/scripts/benchmark_switcher.sh.

private struct Metric: Encodable {
    var id: String
    var label: String
    var median_ms: Double
    var p95_ms: Double
    var runs: Int
}

private struct Report: Encodable {
    var machine: String
    var setup: String
    var metrics: [Metric]
}

/// Times `work`, but not `preparation`. Like a person, it pauses between two key presses, so the
/// processor has slowed down again and every number is higher than without the pause. The pause is
/// also when the app finishes what it does in the background.
private func measure(
    _ id: String,
    _ label: String,
    runs: Int = 100,
    preparation: (Int) -> Void = { _ in },
    work: (Int) -> Void
) -> Metric {
    var samples: [Double] = []
    for run in -20..<runs {
        autoreleasepool {
            preparation(run + 20)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            let start = DispatchTime.now().uptimeNanoseconds
            work(run + 20)
            let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            if run >= 0 {
                samples.append(milliseconds)
            }
        }
    }
    samples.sort()
    func rounded(_ value: Double) -> Double { (value * 100).rounded() / 100 }
    return Metric(
        id: id,
        label: label,
        median_ms: rounded(samples[runs / 2]),
        p95_ms: rounded(samples[runs * 95 / 100]),
        runs: runs
    )
}

private func machine() -> String {
    var size = 0
    sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
    var name = [CChar](repeating: 0, count: max(size, 1))
    sysctlbyname("machdep.cpu.brand_string", &name, &size, nil, 0)
    let version = ProcessInfo.processInfo.operatingSystemVersion
    return "\(String(cString: name)), macOS \(version.majorVersion).\(version.minorVersion)"
}

NSApplication.shared.setActivationPolicy(.prohibited)
// Otherwise macOS makes the pauses longer, because nobody sees anything of this program.
let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Benchmark")
// Never the settings and logs of the person running this.
let workspace = FileManager.default.temporaryDirectory
    .appendingPathComponent("desktop-collections-benchmark-\(UUID().uuidString)", isDirectory: true)
AppPaths.overrideDirectory = workspace
defer { try? FileManager.default.removeItem(at: workspace) }

let setup = BenchmarkSetup()
setup.openUnprepared()
private let report = Report(machine: machine(), setup: BenchmarkSetup.description, metrics: [
    measure("open", "Open the switcher", preparation: { _ in setup.prepareOpening() }, work: { _ in setup.open() }),
    measure("open_unprepared", "Open the switcher right after a change", preparation: { _ in
        setup.prepareNextCollection()
        setup.selectNextCollection()
        setup.close()
    }, work: { _ in setup.openUnprepared() }),
    measure("next_app", "Select the next app", work: { _ in setup.selectNextApp() }),
    measure("next_collection", "Show the next collection", preparation: { _ in setup.prepareNextCollection() }, work: { _ in
        setup.selectNextCollection()
    }),
    measure("search", "Type a search letter", preparation: { run in
        if run % 3 == 0 { setup.clearSearch() }
    }, work: { run in
        setup.type(["s", "t", "o"][run % 3])
    })
])

if CommandLine.arguments.contains("--json") {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    print(String(decoding: try encoder.encode(report), as: UTF8.self))
} else {
    print("\(report.machine): \(report.setup)")
    for metric in report.metrics {
        print(String(format: "  %6.2f ms  (95%% below %6.2f ms)  ", metric.median_ms, metric.p95_ms) + metric.label)
    }
}
