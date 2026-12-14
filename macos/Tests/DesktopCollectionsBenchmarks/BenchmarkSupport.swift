import AppKit
import Foundation

struct BenchmarkResult: Codable {
    var name: String
    var category: String
    var iterations: Int
    var meanMs: Double
    var medianMs: Double
    var p95Ms: Double
    var minMs: Double
}

struct BenchmarkReport: Codable {
    var timestamp: String
    var results: [BenchmarkResult]
    var componentAverageMs: Double
    var compositeOpenMs: Double
    var compositeSearchMs: Double
}

enum BenchmarkRunner {
    static func measure(
        name: String,
        category: String,
        warmup: Int = 5,
        iterations: Int = 40,
        body: () -> Void
    ) -> BenchmarkResult {
        for _ in 0..<warmup {
            autoreleasepool { body() }
        }
        var samplesMs: [Double] = []
        samplesMs.reserveCapacity(iterations)
        for _ in 0..<iterations {
            let start = ProcessInfo.processInfo.systemUptime
            autoreleasepool { body() }
            let elapsedMs = (ProcessInfo.processInfo.systemUptime - start) * 1_000
            samplesMs.append(elapsedMs)
        }
        let sorted = samplesMs.sorted()
        let mean = samplesMs.reduce(0, +) / Double(samplesMs.count)
        let median = sorted[sorted.count / 2]
        let p95Index = min(sorted.count - 1, Int(Double(sorted.count) * 0.95))
        return BenchmarkResult(
            name: name,
            category: category,
            iterations: iterations,
            meanMs: mean,
            medianMs: median,
            p95Ms: sorted[p95Index],
            minMs: sorted[0]
        )
    }

    static func printReport(_ report: BenchmarkReport, baseline: BenchmarkReport? = nil) {
        let baselineByName = Dictionary(
            uniqueKeysWithValues: (baseline?.results ?? []).map { ($0.name, $0) }
        )
        let components = report.results.filter { $0.category == "component" }
        let composites = report.results.filter { $0.category == "composite" }
        let totalComponentMs = components.reduce(0) { $0 + $1.meanMs }

        print("=== macOS Switcher Benchmark (ranked slowest -> fastest) ===")
        for result in components.sorted(by: { $0.meanMs > $1.meanMs }) {
            let share = totalComponentMs > 0 ? (result.meanMs / totalComponentMs) * 100 : 0
            var line = String(
                format: "  %-28s mean=%8.4f ms  median=%8.4f ms  p95=%8.4f ms  share=%5.1f%%",
                (result.name as NSString).utf8String!,
                result.meanMs,
                result.medianMs,
                result.p95Ms,
                share
            )
            if let base = baselineByName[result.name], result.meanMs > 0 {
                let speedup = base.meanMs / result.meanMs
                line += String(format: "  (baseline %.4f ms -> %.2fx)", base.meanMs, speedup)
            }
            print(line)
        }

        print("\n=== End-to-End Switcher Workflows ===")
        for result in composites {
            var line = String(
                format: "  %-28s mean=%8.4f ms  median=%8.4f ms  p95=%8.4f ms",
                (result.name as NSString).utf8String!,
                result.meanMs,
                result.medianMs,
                result.p95Ms
            )
            if let base = baselineByName[result.name], result.meanMs > 0 {
                let speedup = base.meanMs / result.meanMs
                line += String(format: "  (baseline %.4f ms -> %.2fx)", base.meanMs, speedup)
            }
            print(line)
        }

        print(String(
            format: "\nComponent total: %.4f ms (avg %.4f ms/component)",
            totalComponentMs,
            report.componentAverageMs
        ))
        if let baseline {
            let baseTotal = baseline.results.filter { $0.category == "component" }.reduce(0) { $0 + $1.meanMs }
            let totalSpeedup = baseTotal / max(totalComponentMs, 1e-9)
            let openSpeedup = baseline.compositeOpenMs / max(report.compositeOpenMs, 1e-9)
            let searchSpeedup = baseline.compositeSearchMs / max(report.compositeSearchMs, 1e-9)
            let perComponentSpeedups = components.compactMap { result -> Double? in
                guard let base = baselineByName[result.name], result.meanMs > 0 else { return nil }
                return base.meanMs / result.meanMs
            }
            let geoMean = perComponentSpeedups.isEmpty ? 1 :
                exp(perComponentSpeedups.map { log($0) }.reduce(0, +) / Double(perComponentSpeedups.count))
            let arithMean = perComponentSpeedups.isEmpty ? 1 :
                perComponentSpeedups.reduce(0, +) / Double(perComponentSpeedups.count)

            print("=== Speedup vs Baseline ===")
            print(String(format: "  Total component time speedup:   %.2fx (%.4f ms -> %.4f ms)", totalSpeedup, baseTotal, totalComponentMs))
            print(String(format: "  Option+Tab open frame speedup:  %.2fx (%.4f ms -> %.4f ms)", openSpeedup, baseline.compositeOpenMs, report.compositeOpenMs))
            print(String(format: "  Search keystroke speedup:       %.2fx (%.4f ms -> %.4f ms)", searchSpeedup, baseline.compositeSearchMs, report.compositeSearchMs))
            print(String(format: "  Geometric mean component gain:  %.2fx", geoMean))
            print(String(format: "  Arithmetic mean component gain: %.2fx", arithMean))
        }
    }
}

struct BenchmarkFixture {
    let displays: [DisplayInfo]
    let configurations: [DesktopConfiguration]
    let collectionApps: [String: [SwitcherKnownApp]]
    let blockedIDs: Set<String>
    let allDesktopsIDs: Set<String>
    let runningItems: [SwitcherModelRunningItem]
    let usageOrder: [String: TimeInterval]
    let desktopSpaceIDByDisplayID: [String: [Int: SpaceID]]
    let targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>]
    let spaceDescriptorsBySpaceID: [SpaceID: SwitcherUnexpectedSpaceDescriptor]
    let spaceIDsByItemKey: [String: Set<SpaceID>]
    let openWindowSpaceIDsByItemKey: [String: Set<SpaceID>]
    let openWindowItemKeys: Set<String>
    let windowInfoSnapshot: [[String: Any]]
    let windowSpacesByID: [WindowID: [SpaceID]]
    let processIDs: [pid_t]
    let desktopNames: [String: String]
    let iconsByID: [String: NSImage]
    let everywhereConfiguration: DesktopConfiguration
    let visibleFrame: NSRect

    static let quickAccessKey = "__bench_every__"
    static let searchOnlyKey = "__bench_search__"

    static func make() -> BenchmarkFixture {
        let displays = [
            DisplayInfo(id: "display-1", name: "Studio Display", frame: NSRect(x: 0, y: 0, width: 2560, height: 1440)),
            DisplayInfo(id: "display-2", name: "Built-in Retina Display", frame: NSRect(x: 2560, y: 0, width: 1728, height: 1117))
        ]
        let collectionNames = [
            "Default", "Work", "Research", "Writing", "Design",
            "Media", "Comms", "Finance", "System"
        ]
        var configurations: [DesktopConfiguration] = []
        var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]] = ["display-1": [:], "display-2": [:]]
        var targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>] = [:]
        var spaceDescriptorsBySpaceID: [SpaceID: SwitcherUnexpectedSpaceDescriptor] = [:]

        for index in 0..<collectionNames.count {
            let d1 = index + 1
            let d2 = index + 10
            let s1 = SpaceID(100 + d1)
            let s2 = SpaceID(200 + d2)
            desktopSpaceIDByDisplayID["display-1"]?[d1] = s1
            desktopSpaceIDByDisplayID["display-2"]?[d2] = s2
            spaceDescriptorsBySpaceID[s1] = SwitcherUnexpectedSpaceDescriptor(
                displayID: "display-1", label: "M1 D\(d1)", order: d1
            )
            spaceDescriptorsBySpaceID[s2] = SwitcherUnexpectedSpaceDescriptor(
                displayID: "display-2", label: "M2 D\(d2)", order: 1_000 + d2
            )
            let config = DesktopConfiguration(
                id: UUID(),
                name: collectionNames[index],
                assignments: ["display-1": d1, "display-2": d2]
            )
            configurations.append(config)
            targetSpaceIDsByConfigurationID[config.id] = [s1, s2]
        }

        let appNames = [
            "Firefox", "Safari", "Google Chrome", "Visual Studio Code", "Cursor", "Xcode",
            "Terminal", "Ghostty", "Finder", "Notes", "Mail", "Messages",
            "Slack", "Discord", "Notion", "Obsidian", "Joplin", "Figma",
            "Preview", "Activity Monitor", "System Settings", "Calendar", "Reminders", "Music",
            "Spotify", "Claude", "ChatGPT", "Codex", "Ente Auth", "1Password",
            "Docker Desktop", "Postman", "TablePlus", "Linear", "Arc", "Zed",
            "Sublime Text", "VLC", "GIMP", "Blender", "Simulator", "Console",
            "Fork", "Warp", "Raycast", "iTerm2", "KeePassXC", "Telegram",
            "Signal", "WhatsApp", "Zoom", "Books", "Podcasts", "Photos",
            "Maps", "Weather", "Clock", "Calculator", "Voice Memos", "Freeform"
        ]

        let sharedIcon = NSImage(size: NSSize(width: 64, height: 64))
        sharedIcon.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: NSRect(x: 4, y: 4, width: 56, height: 56), xRadius: 12, yRadius: 12).fill()
        sharedIcon.unlockFocus()

        var iconsByID: [String: NSImage] = [:]
        var usageOrder: [String: TimeInterval] = [:]
        var runningItems: [SwitcherModelRunningItem] = []
        var collectionApps: [String: [SwitcherKnownApp]] = [:]
        var spaceIDsByItemKey: [String: Set<SpaceID>] = [:]
        var openWindowSpaceIDsByItemKey: [String: Set<SpaceID>] = [:]
        var openWindowItemKeys: Set<String> = []
        var windowInfoSnapshot: [[String: Any]] = []
        var windowSpacesByID: [WindowID: [SpaceID]] = [:]
        var processIDs: [pid_t] = []

        var nextWindowID: WindowID = 10_000
        for (i, name) in appNames.enumerated() {
            let id = "/Applications/\(name).app"
            let bundleID = "com.example.\(name.lowercased().replacingOccurrences(of: " ", with: "-"))"
            iconsByID[id] = sharedIcon
            usageOrder[id] = Double(1_000 - i * 7)
            let isRunning = i < 36
            if isRunning {
                let pid = pid_t(5_000 + i)
                processIDs.append(pid)
                let item = SwitcherItem(
                    id: id,
                    name: name,
                    application: nil,
                    launchURL: URL(fileURLWithPath: id),
                    iconPath: id
                )
                runningItems.append(SwitcherModelRunningItem(
                    id: id,
                    aliases: [id, bundleID, "/Applications/\(name).app/Contents/MacOS/\(name)", name],
                    item: item
                ))
                let configIdx = i % configurations.count
                let space1 = SpaceID(101 + configIdx)
                let space2 = SpaceID(210 + ((configIdx + 1) % configurations.count))
                var spaces: Set<SpaceID> = [space1]
                if i % 4 == 0 {
                    spaces.insert(space2)
                }
                spaceIDsByItemKey[item.dedupeKey] = spaces
                openWindowSpaceIDsByItemKey[item.dedupeKey] = spaces
                openWindowItemKeys.insert(item.dedupeKey)

                for w in 0..<3 {
                    let wid = nextWindowID
                    nextWindowID += 1
                    windowSpacesByID[wid] = w == 2 && i % 4 == 0 ? [space2] : [space1]
                    windowInfoSnapshot.append([
                        kCGWindowNumber as String: NSNumber(value: wid),
                        kCGWindowLayer as String: NSNumber(value: 0),
                        kCGWindowOwnerPID as String: NSNumber(value: pid),
                        kCGWindowAlpha as String: NSNumber(value: 1.0),
                        kCGWindowBounds as String: ["Width": 1200.0, "Height": 800.0]
                    ])
                }
            }
        }

        // Populate Quick Access (8 apps), Search Only (8 apps), and 9 collections (~9-11 apps each)
        collectionApps[quickAccessKey] = (0..<8).map {
            SwitcherKnownApp(id: "/Applications/\(appNames[$0]).app", name: appNames[$0])
        }
        collectionApps[searchOnlyKey] = (48..<56).map {
            SwitcherKnownApp(id: "/Applications/\(appNames[$0]).app", name: appNames[$0])
        }
        for (cIdx, config) in configurations.enumerated() {
            var apps: [SwitcherKnownApp] = []
            for offset in 0..<10 {
                let appIdx = (cIdx * 5 + offset) % 48
                apps.append(SwitcherKnownApp(
                    id: "/Applications/\(appNames[appIdx]).app",
                    name: appNames[appIdx]
                ))
            }
            collectionApps[config.id.uuidString] = apps
        }

        let blockedIDs: Set<String> = [
            "/Applications/\(appNames[56]).app",
            "/Applications/\(appNames[57]).app"
        ]
        let allDesktopsIDs: Set<String> = [
            "/Applications/\(appNames[0]).app",
            "/Applications/\(appNames[1]).app"
        ]

        return BenchmarkFixture(
            displays: displays,
            configurations: configurations,
            collectionApps: collectionApps,
            blockedIDs: blockedIDs,
            allDesktopsIDs: allDesktopsIDs,
            runningItems: runningItems,
            usageOrder: usageOrder,
            desktopSpaceIDByDisplayID: desktopSpaceIDByDisplayID,
            targetSpaceIDsByConfigurationID: targetSpaceIDsByConfigurationID,
            spaceDescriptorsBySpaceID: spaceDescriptorsBySpaceID,
            spaceIDsByItemKey: spaceIDsByItemKey,
            openWindowSpaceIDsByItemKey: openWindowSpaceIDsByItemKey,
            openWindowItemKeys: openWindowItemKeys,
            windowInfoSnapshot: windowInfoSnapshot,
            windowSpacesByID: windowSpacesByID,
            processIDs: processIDs,
            desktopNames: ["1": "Main", "2": "Code", "3": "Docs", "10": "Side"],
            iconsByID: iconsByID,
            everywhereConfiguration: DesktopConfiguration(
                id: UUID(),
                name: "Quick Access",
                assignments: [:]
            ),
            visibleFrame: NSRect(x: 0, y: 0, width: 1728, height: 1080)
        )
    }
}
