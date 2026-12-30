import Foundation

/// What is known about the past.
struct ActivityHistory: Equatable {
    /// Each opened app of the last year.
    var events: [ActivityEvent] = []
    /// How often each app was opened in all, and how many apps on each day. These plain counts are older than the
    /// events and can be larger.
    var countsByApp: [ActivityKey: Int] = [:]
    var countsByDay: [Int: Int] = [:]
    var total = 0
}

/// What somebody wants to know about the past.
struct ActivityFilter: Equatable {
    enum Span: CaseIterable {
        case week, month, all
    }

    var span = Span.week
    var collection: ActivityKey?
    var app: ActivityKey?
    /// The days of a chosen column, counted since 1970.
    var days: ClosedRange<Int>?
    /// Monday is 0.
    var weekday: Int?
    var hour: Int?

    fileprivate func matches(app other: ActivityKey) -> Bool {
        app.map { $0 == other } ?? true
    }

    fileprivate func matches(collection other: ActivityKey?) -> Bool {
        collection.map { $0 == other } ?? true
    }

    fileprivate func matches(day: Int) -> Bool {
        days?.contains(day) ?? true
    }

    fileprivate func matches(weekday otherWeekday: Int, hour otherHour: Int) -> Bool {
        weekday.map { $0 == otherWeekday } ?? true && hour.map { $0 == otherHour } ?? true
    }
}

/// The numbers for all charts of the page. Each chart ignores what was chosen in itself, so that the choice still has
/// its neighbors to compare with.
struct ActivitySummary: Equatable {
    /// By collection. Without a known one, the count belongs to `nil`.
    typealias Counts = [ActivityKey?: Int]

    struct Column: Equatable {
        let days: ClosedRange<Int>
        var counts: Counts = [:]
    }

    struct App: Equatable {
        let key: ActivityKey
        var counts: Counts = [:]

        var total: Int {
            counts.values.reduce(0, +)
        }
    }

    /// How often one app followed the other, in any order.
    struct Way: Equatable {
        let places: Set<ActivityEvent.Place>
        var count: Int
    }

    private(set) var total = 0
    private(set) var columns: [Column] = []
    /// A row for each day of the week, from Monday, with its hours.
    private(set) var hours = Array(repeating: Array(repeating: 0, count: 24), count: 7)
    private(set) var apps: [App] = []
    private(set) var ways: [Way] = []
    /// The first day with events, if there are plain counts from before it in the chosen time.
    private(set) var detailsStart: Int?

    /// - Parameter firstWeekday: The one that weeks start with. Monday is 0.
    init(of history: ActivityHistory, filter: ActivityFilter, today: Int, firstWeekday: Int = 0) {
        let firstEvent = history.events.map(\.day).min()
        let firstDay = Self.firstDay(of: history, firstEvent: firstEvent, span: filter.span, today: today)
        columns = Self.columns(from: firstDay, to: today, firstWeekday: firstWeekday).map { Column(days: $0) }

        var olderByDay = history.countsByDay
        var olderByApp = history.countsByApp
        var countsByApp: [ActivityKey: Counts] = [:]
        var countsByWay: [Set<ActivityEvent.Place>: Int] = [:]
        for event in history.events {
            let day = event.day
            olderByDay[day]? -= 1
            olderByApp[event.place.app]? -= 1
            guard day >= firstDay, day <= today else {
                continue
            }
            let hour = event.hour % 24
            let weekday = Self.weekday(of: day)
            let collection = event.place.collection
            let isInTime = filter.matches(weekday: weekday, hour: hour)
            let isInDays = filter.matches(day: day)
            let isInCollection = filter.matches(collection: collection)
            let isApp = filter.matches(app: event.place.app)
            if isApp, isInCollection, isInTime, let column = column(of: day) {
                columns[column].counts[collection, default: 0] += 1
            }
            if isApp, isInCollection, isInDays {
                hours[weekday][hour] += 1
            }
            guard isInDays, isInTime else {
                continue
            }
            if isInCollection {
                countsByApp[event.place.app, default: [:]][collection, default: 0] += 1
                total += isApp ? 1 : 0
            }
            if let origin = event.origin, origin != event.place,
               isApp || filter.matches(app: origin.app), isInCollection || filter.matches(collection: origin.collection) {
                countsByWay[[event.place, origin], default: 0] += 1
            }
        }

        olderByDay = olderByDay.filter { $0.value > 0 && $0.key >= firstDay && $0.key <= today }
        olderByApp = olderByApp.filter { $0.value > 0 }
        if filter.collection == nil, filter.weekday == nil, filter.hour == nil {
            if filter.app == nil {
                for (day, count) in olderByDay {
                    if let column = column(of: day) {
                        columns[column].counts[nil, default: 0] += count
                    }
                }
            }
            let isWholeTime = filter.span == .all && filter.days == nil
            if isWholeTime {
                for (app, count) in olderByApp {
                    countsByApp[app, default: [:]][nil, default: 0] += count
                }
            }
            if let app = filter.app {
                total += isWholeTime ? olderByApp[app] ?? 0 : 0
            } else {
                total += isWholeTime
                    ? max(history.total - history.events.count, 0)
                    : olderByDay.filter { filter.matches(day: $0.key) }.values.reduce(0, +)
            }
        }
        apps = countsByApp.map { App(key: $0.key, counts: $0.value) }.sorted {
            ($0.total, $1.key.number) > ($1.total, $0.key.number)
        }
        ways = countsByWay.map { Way(places: $0.key, count: $0.value) }.sorted {
            $0.count > $1.count
        }
        if !olderByDay.isEmpty || filter.span == .all && !olderByApp.isEmpty {
            detailsStart = firstEvent ?? today
        }
    }

    /// The busiest hour of the week.
    var busiest: (weekday: Int, hour: Int)? {
        let highest = hours.joined().max() ?? 0
        guard highest > 0, let weekday = hours.firstIndex(where: { $0.contains(highest) }),
              let hour = hours[weekday].firstIndex(of: highest) else {
            return nil
        }
        return (weekday, hour)
    }

    /// 1970 started on a Thursday.
    static func weekday(of day: Int) -> Int {
        (day + 3) % 7
    }

    private func column(of day: Int) -> Int? {
        var low = 0
        var high = columns.count
        while low < high {
            let middle = (low + high) / 2
            if columns[middle].days.upperBound < day {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < columns.count && columns[low].days.contains(day) ? low : nil
    }

    private static func firstDay(of history: ActivityHistory, firstEvent: Int?, span: ActivityFilter.Span, today: Int) -> Int {
        switch span {
        case .week: today - 6
        case .month: today - 29
        case .all: min(firstEvent ?? today, history.countsByDay.keys.min() ?? today, today - 6)
        }
    }

    /// Days, weeks or months, so that there are never too many.
    static func columns(from first: Int, to last: Int, firstWeekday: Int) -> [ClosedRange<Int>] {
        if last - first < 31 {
            return (first...last).map { $0...$0 }
        }
        if last - first < 26 * 7 {
            let start = first - (weekday(of: first) - firstWeekday + 7) % 7
            return stride(from: start, through: last, by: 7).map { $0...min($0 + 6, last) }
        }
        var columns: [ClosedRange<Int>] = []
        var day = first
        while day <= last {
            let month = daysOfMonth(around: day)
            columns.append(month.lowerBound...min(month.upperBound, last))
            day = month.upperBound + 1
        }
        return columns
    }

    private static let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func daysOfMonth(around day: Int) -> ClosedRange<Int> {
        guard let month = calendar.dateInterval(of: .month, for: date(of: day)) else {
            return day...day
        }
        return Int(month.start.timeIntervalSince1970 / 86_400)...Int(month.end.timeIntervalSince1970 / 86_400) - 1
    }

    /// Midnight in UTC, so it has to be shown with a formatter for UTC.
    static func date(of day: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(day) * 86_400)
    }
}
