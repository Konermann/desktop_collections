import Foundation

/// The days of Robin before the screenshots: work in the morning, lectures and texts after that, and the rest of life in
/// the evening and at the weekend.
struct DemoActivity {
    private(set) var history = ActivityHistory()
    private(set) var names: [ActivityKey: String] = [:]
    private var numbers = Numbers()

    /// How often one app follows another. Apps without an entry can follow any.
    private static let habits: [DemoStory.Collection: [(from: String, to: String, weight: Double)]] = [
        .work: [
            ("VS Code", "Google Chrome", 9), ("Google Chrome", "VS Code", 9), ("Google Chrome", "Outlook", 3),
            ("Outlook", "Google Chrome", 3), ("Outlook", "Calendar", 2), ("Calendar", "Outlook", 1), ("VS Code", "Finder", 2),
            ("Finder", "VS Code", 2), ("Google Chrome", "Notes", 1), ("Notes", "Google Chrome", 1), ("Outlook", "Zoom", 1),
            ("Zoom", "Notes", 1)
        ],
        .study: [
            ("Firefox", "Word", 7), ("Word", "Firefox", 6), ("Firefox", "Preview", 5), ("Preview", "Word", 4),
            ("Preview", "Firefox", 3), ("Word", "Preview", 2), ("Firefox", "Notes", 2), ("Notes", "Firefox", 2),
            ("Zoom", "Firefox", 1), ("Firefox", "Finder", 1), ("Finder", "Preview", 1)
        ],
        .personal: [
            ("Safari", "WhatsApp", 6), ("WhatsApp", "Safari", 5), ("Safari", "Music", 3), ("Music", "Safari", 2),
            ("WhatsApp", "Photos", 2), ("Photos", "WhatsApp", 2), ("Music", "Steam", 1), ("Steam", "WhatsApp", 1),
            ("Safari", "Maps", 1), ("Maps", "Safari", 1)
        ]
    ]

    /// Fills the page Activity with the month before a Tuesday in December.
    static func show(in app: AppCoordinator) {
        let evening = DateComponents(calendar: .current, year: 2026, month: 12, day: 22, hour: 20).date!
        let demo = DemoActivity(until: evening)
        let activity = app.usageStatisticsController
        activity.words = ActivityWords(locale: Locale(identifier: "en_GB"))
        activity.words.calendar.firstWeekday = 2
        activity.filter.span = .month
        activity.show(demo.history, names: demo.names, now: evening)
    }

    /// - Parameter date: The last day, up to its hour.
    init(until date: Date, days: Int = 120) {
        for app in DemoStory.apps {
            names[Self.key(of: app.name)] = app.name
        }
        let now = ActivityEvent.hour(of: date)
        var place: (app: String, collection: DemoStory.Collection)?
        for hour in (now / 24 - days + 1) * 24...now {
            guard let collection = collection(at: hour) else {
                continue
            }
            for _ in 0..<numbers.next(from: 2, to: 9) {
                let habits = (Self.habits[collection] ?? []).filter { $0.from == place?.app }
                let choices = habits.isEmpty ? Self.habits[collection] ?? [] : habits
                let next = numbers.choice(of: choices.map(\.to), weights: choices.map(\.weight))
                history.events.append(ActivityEvent(
                    hour: hour,
                    place: Self.place(next, collection),
                    origin: place.map { Self.place($0.app, $0.collection) }
                ))
                place = (next, collection)
            }
        }
        history.total = history.events.count
    }

    static func key(of app: String) -> ActivityKey {
        let demo = DemoStory.apps.first { $0.name == app }
        guard let key = demo.flatMap({ ActivityKey(identifier: DemoStory.bundleURL(for: $0).path) }) else {
            fatalError("DemoStory.swift does not know \(app).")
        }
        return key
    }

    private static func place(_ app: String, _ collection: DemoStory.Collection) -> ActivityEvent.Place {
        ActivityEvent.Place(app: key(of: app), collection: ActivityKey(identifier: collection.id.uuidString))
    }

    private mutating func collection(at hour: Int) -> DemoStory.Collection? {
        let isWeekend = ActivitySummary.weekday(of: hour / 24) >= 5
        let chance = numbers.next()
        switch hour % 24 {
        case 9...13 where !isWeekend: return chance < 0.92 ? .work : .personal
        case 14 where !isWeekend: return chance < 0.4 ? .work : nil
        case 15...18 where !isWeekend: return chance < 0.75 ? .study : nil
        case 19...22: return chance < 0.55 ? .personal : chance < 0.7 && !isWeekend ? .study : nil
        case 11...18 where isWeekend: return chance < 0.3 ? .personal : chance < 0.45 ? .study : nil
        default: return nil
        }
    }

    /// The same numbers every time, so that new pictures only change with the app.
    private struct Numbers {
        private var state: UInt64 = 42

        mutating func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 33) / Double(1 << 31)
        }

        mutating func next(from low: Int, to high: Int) -> Int {
            low + Int(next() * Double(high - low + 1))
        }

        mutating func choice(of names: [String], weights: [Double]) -> String {
            var rest = next() * weights.reduce(0, +)
            for (name, weight) in zip(names, weights) {
                rest -= weight
                if rest < 0 {
                    return name
                }
            }
            return names[names.count - 1]
        }
    }
}
