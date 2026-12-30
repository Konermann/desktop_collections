import SwiftUI

/// What the page Activity shows, and what the user has chosen there.
final class UsageStatisticsController: ObservableObject {
    struct Collection: Identifiable {
        let id: ActivityKey
        let name: String
        let color: BubbleColor
    }

    struct App {
        let name: String
        let icon: NSImage
    }

    /// A part of a column or a bar.
    struct Segment: Identifiable {
        let id: Int
        let name: String
        let color: Color
        let count: Int

        var isCollection: Bool {
            id >= 0
        }
    }

    var words = ActivityWords()
    private unowned let app: AppCoordinator
    @Published private(set) var isRecording = false
    @Published var filter = ActivityFilter() {
        didSet {
            if filter != oldValue {
                summarize()
            }
        }
    }
    @Published private(set) var summary: ActivitySummary
    /// The collections in the order of the settings, but only those with something to show.
    @Published private(set) var collections: [Collection] = []
    private(set) var ring = ActivityRing()
    private(set) var apps: [ActivityKey: App] = [:]
    private var history = ActivityHistory()
    private var today = 0
    private var hasChosenSpan = false

    init(app: AppCoordinator) {
        self.app = app
        summary = ActivitySummary(of: history, filter: ActivityFilter(), today: 0)
    }

    var isEmpty: Bool {
        history.events.isEmpty && history.total == 0
    }

    func refresh() {
        isRecording = app.switcherCoordinator.usageController.isTrackingEnabled
        app.switcherCoordinator.usageController.loadHistory { [weak self] history, names in
            self?.show(history, names: names)
        }
    }

    /// A year of it can need some megabytes. Opening the page loads it again.
    func forgetHistory() {
        history = ActivityHistory()
        apps = [:]
        summarize()
    }

    func show(_ history: ActivityHistory, names: [ActivityKey: String], now: Date = Date()) {
        self.history = history
        today = ActivityEvent.hour(of: now) / 24
        apps = apps(named: names)

        let known = Set(history.events.compactMap(\.place.collection))
        collections = app.settings.configurations.compactMap { collection in
            guard let key = ActivityKey(identifier: collection.id.uuidString), known.contains(key) else {
                return nil
            }
            return Collection(id: key, name: collection.name, color: BubbleColor(of: collection))
        }
        if !hasChosenSpan, !isEmpty {
            hasChosenSpan = true
            // Right after the update that brought the journal, only the plain counts have something to show.
            let firstDay = history.events.map(\.day).min() ?? today
            if firstDay > today - 6, history.total > history.events.count {
                filter.span = .all
            }
        }
        // The chosen collection can be gone by now.
        if collection(filter.collection) == nil {
            filter.collection = nil
        }
        summarize()
    }

    private func summarize() {
        summary = ActivitySummary(of: history, filter: filter, today: today, firstWeekday: words.firstWeekday)
        ring = ActivityRing(ways: summary.ways.filter { way in
            way.places.allSatisfy { apps[$0.app] != nil }
        }, collections: collections.map(\.id))
    }

    /// The apps with their icons. The journal also knows some that are gone, and keeps the name that they had.
    private func apps(named names: [ActivityKey: String]) -> [ActivityKey: App] {
        let used = Set(history.events.flatMap { [$0.place.app, $0.origin?.app].compactMap { $0 } }).union(names.keys)
        var apps: [ActivityKey: App] = [:]
        for known in app.appSettingsController.knownApps() {
            if let key = ActivityKey(identifier: known.entry.id), used.contains(key), apps[key] == nil {
                apps[key] = App(name: known.name, icon: known.icon())
            }
        }
        for (key, name) in names where apps[key] == nil {
            apps[key] = App(name: name, icon: NSImage(named: NSImage.applicationIconName) ?? NSImage())
        }
        return apps
    }

    // MARK: Words

    func name(of app: ActivityKey) -> String {
        apps[app]?.name ?? "Unknown app"
    }

    func collection(_ key: ActivityKey?) -> Collection? {
        collections.first { $0.id == key }
    }

    /// The parts of a count, in the order of the collections. What belongs to none of them comes last.
    func segments(_ counts: ActivitySummary.Counts) -> [Segment] {
        var segments = collections.enumerated().map { index, collection in
            Segment(id: index, name: collection.name, color: Color(collection.color), count: counts[collection.id] ?? 0)
        }
        let others = counts.values.reduce(0, +) - segments.map(\.count).reduce(0, +)
        segments.append(Segment(id: -1, name: "others", color: Color.primary.opacity(0.24), count: others))
        return segments.filter { $0.count > 0 }
    }

    /// "64 times: Study 40, Work 24" or "64 times in Study".
    func describe(_ counts: ActivitySummary.Counts) -> String {
        let segments = segments(counts)
        let total = words.times(segments.map(\.count).reduce(0, +))
        guard segments.contains(where: \.isCollection) else {
            return total
        }
        return segments.count == 1
            ? "\(total) in \(segments[0].name)"
            : total + ": " + segments.map { "\($0.name) \($0.count.formatted())" }.joined(separator: ", ")
    }

    var sentence: [ActivityWords.Part] {
        words.sentence(
            count: summary.total,
            app: filter.app.map(name),
            collection: collection(filter.collection)?.name,
            filter: filter
        )
    }

    /// Older versions of the app only counted apps and days.
    var limit: String? {
        summary.detailsStart.map { "Before \(words.shortDate(of: $0)), only totals were counted." }
    }

    // MARK: Changes

    func setRecording(_ isOn: Bool) {
        app.settingsService.setSwitcherUsageTrackingEnabled(isOn)
        app.saveSettings()
        if !isOn {
            app.switcherCoordinator.usageController.flush()
        }
        refresh()
        app.logChange("Remember which apps you open: \(isOn ? "on" : "off").")
    }

    func askToClear() {
        let question = Question(
            title: "Clear the statistics?",
            losses: ["All counts of the apps you have opened, and when you opened them"],
            keeps: ["Your collections and settings"],
            answers: ["Clear Statistics"]
        )
        question.ask(on: app.window) { [weak self] _ in
            guard let self else {
                return
            }
            app.switcherCoordinator.usageController.clearStatistics()
            filter = ActivityFilter()
            hasChosenSpan = false
            refresh()
            app.logChange("Cleared the statistics.")
        }
    }
}
