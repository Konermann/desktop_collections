import Foundation

/// Says in words what the page Activity shows.
struct ActivityWords {
    var calendar = Calendar.current
    var locale = Locale.current

    // MARK: The sentence on top

    struct Part: Equatable {
        let text: String
        var isImportant = false
    }

    /// For example "You opened Firefox 12 times in Study in the last 7 days."
    func sentence(count: Int, app: String?, collection: String?, filter: ActivityFilter) -> [Part] {
        var parts = [
            Part(text: "You opened "),
            app.map { Part(text: $0, isImportant: true) } ?? Part(text: "apps"),
            Part(text: " "),
            Part(text: times(count), isImportant: true)
        ]
        if let collection {
            parts += [Part(text: " in "), Part(text: collection, isImportant: true)]
        }
        if let days = filter.days {
            parts.append(Part(text: " " + self.days(days)))
        } else {
            switch filter.span {
            case .week: parts.append(Part(text: " in the last 7 days"))
            case .month: parts.append(Part(text: " in the last 30 days"))
            case .all: parts.append(Part(text: " so far"))
            }
        }
        if let time = time(weekday: filter.weekday, hour: filter.hour) {
            parts.append(Part(text: ", " + time))
        }
        return parts + [Part(text: ".")]
    }

    func times(_ count: Int) -> String {
        count == 1 ? "once" : "\(count.formatted(.number.locale(locale))) times"
    }

    func perDay(_ count: Int, days: Int) -> String {
        let average = Double(count) / Double(max(days, 1))
        return average < 0.75 ? "Less than once a day" : "About \(times(Int(average.rounded()))) a day"
    }

    // MARK: Days

    /// "on Tuesday, 22 December", "from 7 Dec to 13 Dec" or "in December 2026".
    func days(_ days: ClosedRange<Int>) -> String {
        days.count == 1 ? "on \(name(of: days))" : isMonth(days) ? "in \(name(of: days))" : "from \(name(of: days))"
    }

    /// "Tuesday, 22 December", "7 Dec to 13 Dec" or "December 2026".
    func name(of days: ClosedRange<Int>) -> String {
        if days.count == 1 {
            return format(days.lowerBound, utc.weekday(.wide).day().month(.wide))
        }
        if isMonth(days) {
            return format(days.lowerBound, utc.month(.wide).year())
        }
        return [days.lowerBound, days.upperBound].map { format($0, utc.day().month(.abbreviated)) }.joined(separator: " to ")
    }

    /// "22 December".
    func shortDate(of day: Int) -> String {
        format(day, utc.day().month(.wide))
    }

    /// Below a column of the chart.
    func shortName(of days: ClosedRange<Int>, amongDays count: Int) -> String {
        if days.count == 1, count <= 14 {
            return format(days.lowerBound, utc.weekday(.abbreviated))
        }
        return format(days.lowerBound, isMonth(days) ? utc.month(.abbreviated) : utc.day().month(.abbreviated))
    }

    /// The first column of the chart can start within its month, the last one ends today.
    private func isMonth(_ days: ClosedRange<Int>) -> Bool {
        days.count > 7
    }

    private func format(_ day: Int, _ style: Date.FormatStyle) -> String {
        ActivitySummary.date(of: day).formatted(style)
    }

    /// The days are midnight in UTC.
    private var utc: Date.FormatStyle {
        Date.FormatStyle(locale: locale, timeZone: .gmt)
    }

    // MARK: Hours

    /// "on Tuesdays from 10 to 11", or only one of the two.
    func time(weekday: Int?, hour: Int?) -> String? {
        let parts = [weekday.map { "on \(self.weekday($0))s" }, hour.map { "from \(self.hours($0))" }]
        let words = parts.compactMap { $0 }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// Monday is 0.
    func weekday(_ weekday: Int, isShort: Bool = false) -> String {
        // The first Monday after 1970 has begun is day 4.
        format(4 + weekday, isShort ? utc.weekday(.abbreviated) : utc.weekday(.wide))
    }

    /// "10 to 11", or "10 AM to 11 AM" where people count like that.
    func hours(_ hour: Int) -> String {
        "\(self.hour(hour)) to \(self.hour(hour + 1))"
    }

    func hour(_ hour: Int) -> String {
        guard hasTwelveHours else {
            return String(hour)
        }
        return Date(timeIntervalSince1970: TimeInterval(hour) * 3_600)
            .formatted(utc.hour(.defaultDigits(amPM: .abbreviated)))
    }

    private var hasTwelveHours: Bool {
        DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") ?? false
    }

    /// Monday is 0.
    var firstWeekday: Int {
        (calendar.firstWeekday + 5) % 7
    }
}
