import AppKit

/// The invented person behind every screenshot: Robin studies, works part time as a developer and
/// has a life outside of both. One laptop, one monitor, three collections.
///
/// Edit this file to change what the screenshots show. Nothing here is read from the real computer
/// except the icons of apps that are installed.
enum DemoStory {
    enum Collection: Int, CaseIterable {
        case work, study, personal

        var title: String {
            switch self {
            case .work: "Work"
            case .study: "Study"
            case .personal: "Personal"
            }
        }

        var id: UUID {
            UUID(uuidString: "00000000-0000-4000-8000-00000000000\(rawValue + 1)")!
        }

        var laptopDesktop: Int { rawValue + 1 }
        var monitorDesktop: Int { rawValue + 1 + Collection.allCases.count }

        var configuration: DesktopConfiguration {
            DesktopConfiguration(
                id: id,
                name: title,
                assignments: [
                    Display.laptop.rawValue: laptopDesktop,
                    Display.monitor.rawValue: monitorDesktop
                ],
                colorNumber: rawValue
            )
        }
    }

    enum Display: String, CaseIterable {
        case laptop, monitor

        var title: String {
            switch self {
            case .laptop: "Built-in Display"
            case .monitor: "Studio Display"
            }
        }

        /// Invented identifier of the macOS Space behind a desktop.
        func spaceID(for collection: Collection) -> SpaceID {
            switch self {
            case .laptop: SpaceID(100 + collection.laptopDesktop)
            case .monitor: SpaceID(200 + collection.monitorDesktop)
            }
        }
    }

    struct Window {
        var display: Display
        var collection: Collection
    }

    struct App {
        var name: String
        /// Bundle names to look for. The first installed one provides the icon.
        var bundles: [String]
        /// Collections the app is assigned to.
        var collections: [Collection] = []
        var isQuickAccess = false
        var isOnlyInSearch = false
        /// Quick Access apps that keep a separate window for every collection.
        var opensWindowPerCollection = false
        /// Where the app has windows right now. Empty means it is not running.
        var windows: [Window] = []
        /// Launches so far. Frequently used apps get larger icons.
        var uses: Int
    }

    /// Most recently used first.
    static let apps: [App] = [
        App(
            name: "Google Chrome",
            bundles: ["Google Chrome", "Safari"],
            collections: [.work],
            windows: [Window(display: .laptop, collection: .work)],
            uses: 90
        ),
        // Left on the Study desktop by accident: red in Work, green in Study.
        App(
            name: "VS Code",
            bundles: ["Visual Studio Code", "Xcode"],
            collections: [.work],
            windows: [Window(display: .laptop, collection: .study)],
            uses: 60
        ),
        // A private chat that is open on the Work desktop: green in Work, red in Personal.
        App(
            name: "WhatsApp",
            bundles: ["WhatsApp", "Messages"],
            collections: [.personal],
            windows: [Window(display: .laptop, collection: .work)],
            uses: 30
        ),
        App(
            name: "Finder",
            bundles: ["Finder"],
            isQuickAccess: true,
            opensWindowPerCollection: true,
            windows: [
                Window(display: .laptop, collection: .work),
                Window(display: .laptop, collection: .personal)
            ],
            uses: 40
        ),
        App(
            name: "Outlook",
            bundles: ["Microsoft Outlook", "Mail"],
            collections: [.work],
            windows: [Window(display: .monitor, collection: .work)],
            uses: 26
        ),
        App(
            name: "Notes",
            bundles: ["Notes"],
            isQuickAccess: true,
            opensWindowPerCollection: true,
            windows: [
                Window(display: .monitor, collection: .work),
                Window(display: .monitor, collection: .study)
            ],
            uses: 34
        ),
        // For meetings and for lectures.
        App(name: "Zoom", bundles: ["zoom.us", "FaceTime"], collections: [.work, .study], uses: 4),
        App(
            name: "Music",
            bundles: ["Spotify", "Music"],
            collections: [.personal],
            isQuickAccess: true,
            windows: [Window(display: .monitor, collection: .personal)],
            uses: 24
        ),
        App(name: "Calendar", bundles: ["Calendar"], isQuickAccess: true, uses: 8),
        App(
            name: "Firefox",
            bundles: ["Firefox", "Safari"],
            collections: [.study],
            windows: [Window(display: .laptop, collection: .study)],
            uses: 48
        ),
        App(
            name: "Word",
            bundles: ["Microsoft Word", "Pages", "TextEdit"],
            collections: [.study],
            windows: [Window(display: .monitor, collection: .study)],
            uses: 24
        ),
        App(
            name: "Preview",
            bundles: ["Preview"],
            collections: [.study],
            windows: [Window(display: .monitor, collection: .study)],
            uses: 12
        ),
        App(
            name: "Safari",
            bundles: ["Safari"],
            collections: [.personal],
            windows: [Window(display: .laptop, collection: .personal)],
            uses: 36
        ),
        App(
            name: "Photos",
            bundles: ["Photos"],
            collections: [.personal],
            windows: [Window(display: .monitor, collection: .personal)],
            uses: 16
        ),
        App(name: "Steam", bundles: ["Steam", "Games", "Chess"], collections: [.personal], uses: 10),
        App(name: "Maps", bundles: ["Maps"], collections: [.personal], uses: 5),
        App(name: "Calculator", bundles: ["Calculator"], isOnlyInSearch: true, uses: 3),
        App(name: "System Settings", bundles: ["System Settings"], isOnlyInSearch: true, uses: 2)
    ]

    static func bundleURL(for app: App) -> URL {
        let folders = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            "/System/Cryptexes/App/System/Applications",
            "/System/Library/CoreServices"
        ]
        for bundle in app.bundles {
            for folder in folders {
                let url = URL(fileURLWithPath: folder).appendingPathComponent("\(bundle).app")
                if FileManager.default.fileExists(atPath: url.path) {
                    return url
                }
            }
        }
        fatalError("No installed app provides an icon for \(app.name). Add a fallback in DemoStory.swift.")
    }
}
