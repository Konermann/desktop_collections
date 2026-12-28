import SwiftUI

/// How much happened on each day, week or month.
struct DaysChart: View {
    private static let height: CGFloat = 96
    /// From this number on, there is not enough space for all numbers and names.
    private static let crowded = 14

    @ObservedObject var controller: UsageStatisticsController
    @State private var pointedDays: ClosedRange<Int>?

    var body: some View {
        let columns = controller.summary.columns
        SettingsSection(title, note: note) {
            SettingsBox(padding: 14) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(columns.enumerated()), id: \.element.days.lowerBound) { index, column in
                        self.column(column, showsName: showsName(at: index))
                    }
                }
            }
        }
        .animation(.smooth(duration: 0.4), value: columns)
        .animation(.easeOut(duration: 0.14), value: pointedDays)
    }

    private var title: String {
        switch controller.summary.columns.first?.days.count ?? 1 {
        case 1: "Days"
        case 2...7: "Weeks"
        default: "Months"
        }
    }

    private var note: String {
        let columns = controller.summary.columns
        if let days = pointedDays ?? controller.filter.days, let column = columns.first(where: { $0.days == days }) {
            let name = controller.words.name(of: days)
            return name.prefix(1).uppercased() + name.dropFirst() + ", " + controller.describe(column.counts)
        }
        // Days before the first count say nothing about a usual day.
        let first = columns.firstIndex { !$0.counts.isEmpty } ?? 0
        let days = columns[first...].map(\.days.count).reduce(0, +)
        let total = columns.flatMap(\.counts.values).reduce(0, +)
        return controller.words.perDay(total, days: days)
    }

    /// If there are many columns, only some have a name below them: each Monday, or every few weeks.
    private func showsName(at index: Int) -> Bool {
        let columns = controller.summary.columns
        guard columns.count > Self.crowded else {
            return true
        }
        return columns[index].days.count == 1
            ? ActivitySummary.weekday(of: columns[index].days.lowerBound) == controller.words.firstWeekday
            : (columns.count - 1 - index) % 5 == 0
    }

    private func column(_ column: ActivitySummary.Column, showsName: Bool) -> some View {
        let columns = controller.summary.columns
        let total = column.counts.values.reduce(0, +)
        let highest = max(columns.map { $0.counts.values.reduce(0, +) }.max() ?? 0, 1)
        let chosen = controller.filter.days
        let isPointedAt = pointedDays == column.days
        let isCrowded = columns.count > Self.crowded
        return Button {
            controller.filter.days = chosen == column.days ? nil : column.days
        } label: {
            VStack(spacing: 0) {
                Text(total.formatted())
                    .monospacedDigit()
                    .fixedSize()
                    .foregroundStyle(total == 0 ? .secondary : .primary)
                    .opacity(isCrowded && !isPointedAt && chosen != column.days ? 0 : 1)
                    .frame(width: 1)
                    .padding(.bottom, 4)
                stack(column, height: Self.height * CGFloat(total) / CGFloat(highest))
                    .padding(.horizontal, isCrowded ? 2.5 : 8)
                Rectangle()
                    .fill(Color.primary.opacity(0.15))
                    .frame(height: 1)
                Text(controller.words.shortName(of: column.days, amongDays: columns.count))
                    .foregroundStyle(isPointedAt || chosen == column.days ? .primary : .secondary)
                    .fixedSize()
                    .frame(width: 1)
                    .opacity(showsName ? 1 : 0)
                    .padding(.top, 5)
            }
            .frame(maxWidth: .infinity, minHeight: Self.height + 42, alignment: .bottom)
            .background(
                Color.accentColor.opacity(chosen == column.days ? 0.18 : isPointedAt ? 0.09 : 0),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .opacity(chosen != nil && chosen != column.days && !isPointedAt ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isInside in
            if isInside {
                pointedDays = column.days
            } else if pointedDays == column.days {
                pointedDays = nil
            }
        }
        .accessibilityLabel(controller.words.name(of: column.days))
        .accessibilityValue(controller.describe(column.counts))
        .accessibilityAddTraits(chosen == column.days ? .isSelected : [])
    }

    /// The collections of a column on top of each other, the first one at the bottom.
    private func stack(_ column: ActivitySummary.Column, height: CGFloat) -> some View {
        let segments = controller.segments(column.counts)
        let total = CGFloat(max(segments.map(\.count).reduce(0, +), 1))
        let gaps = CGFloat(max(segments.count - 1, 0)) * 2
        return VStack(spacing: 2) {
            ForEach(segments.reversed()) { segment in
                segment.color.frame(height: max((height - gaps) * CGFloat(segment.count) / total, 1))
            }
        }
        .frame(maxWidth: 26)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
    }
}

// MARK: - Hours

/// The usual week: a field for each hour, darker if more happens in it. The fields come closer to the pointer.
struct HoursChart: View {
    @ObservedObject var controller: UsageStatisticsController
    @State private var pointer = CGPoint.zero
    @State private var pull = 0.0
    @State private var pointedField: WeekGrid.Field?

    var body: some View {
        let grid = WeekGrid(firstWeekday: controller.words.firstWeekday)
        SettingsSection("Hours", note: note) {
            SettingsBox(padding: 14) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(grid.weekdays, id: \.self, content: weekdayButton)
                    }
                    VStack(spacing: 4) {
                        GeometryReader { area in
                            fields(grid, in: area.size)
                        }
                        .frame(height: WeekGrid.rowHeight * 7)
                        hourNames
                    }
                }
            }
        }
        .animation(.smooth(duration: 0.4), value: controller.summary.hours)
    }

    private var note: String {
        let words = controller.words
        let hours = controller.summary.hours
        if let weekday = pointedField?.weekday ?? controller.filter.weekday {
            guard let hour = pointedField?.hour ?? controller.filter.hour else {
                return "\(words.weekday(weekday))s, \(words.times(hours[weekday].reduce(0, +)))"
            }
            return "\(words.weekday(weekday))s from \(words.hours(hour)), \(words.times(hours[weekday][hour]))"
        }
        guard let busiest = controller.summary.busiest else {
            return "No hours in this time"
        }
        return "Most on \(words.weekday(busiest.weekday))s from \(words.hours(busiest.hour))"
    }

    private func weekdayButton(_ weekday: Int) -> some View {
        let filter = controller.filter
        let isChosen = filter.weekday == weekday && filter.hour == nil
        return Button {
            (controller.filter.weekday, controller.filter.hour) = (isChosen ? nil : weekday, nil)
        } label: {
            Text(controller.words.weekday(weekday, isShort: true))
                .foregroundStyle(filter.weekday == weekday || pointedField?.weekday == weekday ? .primary : .secondary)
                .fontWeight(filter.weekday == weekday ? .semibold : .regular)
                .frame(minWidth: 30, minHeight: WeekGrid.rowHeight, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show only \(controller.words.weekday(weekday))s")
        .accessibilityLabel(controller.words.weekday(weekday))
        .accessibilityValue(controller.words.times(controller.summary.hours[weekday].reduce(0, +)))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func fields(_ grid: WeekGrid, in size: CGSize) -> some View {
        let filter = controller.filter
        let highest = Double(max(controller.summary.hours.joined().max() ?? 0, 1))
        let strengths = grid.weekdays.flatMap { weekday in
            controller.summary.hours[weekday].enumerated().map { hour, count in
                let isShown = (filter.weekday ?? weekday) == weekday && (filter.hour ?? hour) == hour
                return count == 0 ? 0 : (0.2 + 0.8 * (Double(count) / highest).squareRoot()) * (isShown ? 1 : 0.35)
            }
        }
        return WeekFields(
            strengths: AnimatableNumbers(strengths),
            pull: pull,
            pointer: pointer,
            pointedField: pointedField.map { grid.index(of: $0) },
            color: controller.collection(filter.collection).map { Color($0.color) } ?? .accentColor
        )
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                pointer = location
                pointedField = grid.field(at: location, in: size)
                if pull == 0 {
                    withAnimation(.easeOut(duration: 0.18)) { pull = 1 }
                }
            case .ended:
                pointedField = nil
                withAnimation(.easeOut(duration: 0.25)) { pull = 0 }
            }
        }
        .onTapGesture { location in
            guard let field = grid.field(at: location, in: size) else {
                return
            }
            let isChosen = filter.weekday == field.weekday && filter.hour == field.hour
            (controller.filter.weekday, controller.filter.hour) = isChosen ? (nil, nil) : (field.weekday, field.hour)
        }
        .accessibilityHidden(true)
    }

    private var hourNames: some View {
        HStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(controller.words.hour(hour))
                    .font(.caption)
                    .foregroundStyle(hour == pointedField?.hour ? .primary : .secondary)
                    .fixedSize()
                    .frame(width: 1)
                    .opacity(hour % 3 == 0 && pointedField == nil || hour == pointedField?.hour ? 1 : 0)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Where the hours of the week are.
struct WeekGrid {
    static let rowHeight: CGFloat = 21

    struct Field: Equatable {
        /// Monday is 0.
        let weekday: Int
        let hour: Int
    }

    let firstWeekday: Int

    /// From top to bottom.
    var weekdays: [Int] {
        (0..<7).map { ($0 + firstWeekday) % 7 }
    }

    func field(at location: CGPoint, in size: CGSize) -> Field? {
        let row = Int((location.y / Self.rowHeight).rounded(.down))
        let hour = Int((location.x / size.width * 24).rounded(.down))
        guard (0..<7).contains(row), (0..<24).contains(hour) else {
            return nil
        }
        return Field(weekday: weekdays[row], hour: hour)
    }

    func index(of field: Field) -> Int {
        (field.weekday - firstWeekday + 7) % 7 * 24 + field.hour
    }
}

private struct WeekFields: View, Animatable {
    var strengths: AnimatableNumbers
    /// How much the fields react to the pointer.
    var pull: Double
    let pointer: CGPoint
    let pointedField: Int?
    let color: Color

    var animatableData: AnimatablePair<AnimatableNumbers, Double> {
        get { AnimatablePair(strengths, pull) }
        set { (strengths, pull) = (newValue.first, newValue.second) }
    }

    var body: some View {
        Canvas { context, size in
            let width = size.width / 24
            for (index, strength) in strengths.values.enumerated() {
                let center = CGPoint(
                    x: (CGFloat(index % 24) + 0.5) * width,
                    y: (CGFloat(index / 24) + 0.5) * WeekGrid.rowHeight
                )
                let distance = hypot(center.x - pointer.x, center.y - pointer.y)
                let nearness = pull * max(1 - distance / 70, 0)
                let growth = nearness * nearness * 5
                let field = CGRect(
                    x: center.x - width / 2 + 1.5 - growth / 2,
                    y: center.y - WeekGrid.rowHeight / 2 + 1.5 - growth / 2,
                    width: width - 3 + growth,
                    height: WeekGrid.rowHeight - 3 + growth
                )
                let shape = Path(roundedRect: field, cornerRadius: 4, style: .continuous)
                context.fill(shape, with: .color(.primary.opacity(0.055 + 0.05 * nearness)))
                if strength > 0 {
                    context.fill(shape, with: .color(color.opacity(strength)))
                }
                if index == pointedField {
                    context.stroke(shape, with: .color(.accentColor.opacity(pull)), lineWidth: 2)
                }
            }
        }
    }
}

/// Numbers that go to their new values together.
struct AnimatableNumbers: VectorArithmetic {
    static let zero = AnimatableNumbers([])
    private(set) var values: [Double]

    init(_ values: [Double]) {
        self.values = values
    }

    static func + (first: Self, second: Self) -> Self {
        combined(first, second, +)
    }

    static func - (first: Self, second: Self) -> Self {
        combined(first, second, -)
    }

    mutating func scale(by factor: Double) {
        for index in values.indices {
            values[index] *= factor
        }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }

    /// The empty `zero` counts as many zeros.
    private static func combined(_ first: Self, _ second: Self, _ operation: (Double, Double) -> Double) -> Self {
        let count = max(first.values.count, second.values.count)
        return Self((0..<count).map { index in
            operation(
                index < first.values.count ? first.values[index] : 0,
                index < second.values.count ? second.values[index] : 0
            )
        })
    }
}
