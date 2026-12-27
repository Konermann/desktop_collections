import SwiftUI

struct ActivityPage: View {
    private static let timeAgo = Date.RelativeFormatStyle(
        presentation: .named,
        capitalizationContext: .beginningOfSentence
    )

    @ObservedObject var controller: UsageStatisticsController

    var body: some View {
        SettingsPage {
            SettingsSection("Statistics", note: "The counts stay on this Mac. They decide which icons are larger.") {
                SettingsBox {
                    SettingsSwitch(
                        title: "Count how often you open each app",
                        isOn: controller.isRecording,
                        change: controller.setRecording
                    )
                }
            }
            if controller.apps.isEmpty {
                Text("Nothing here yet. Open some apps with the switcher.").foregroundStyle(.secondary)
            } else {
                summary
                SettingsSection("Last 7 days", note: "How many apps you opened on each day.") {
                    SettingsBox(padding: 14) {
                        DayColumns(days: controller.statistics.recentDays.suffix(7))
                    }
                }
                SettingsSection("Most used apps", note: "How often you opened them, and when you last did.") {
                    SettingsBox(padding: 14) {
                        AppBars(apps: controller.apps)
                    }
                }
                DangerZone {
                    DangerRow(
                        title: "Clear the statistics",
                        detail: "Deletes all counts. Your collections and settings stay.",
                        button: "Clear Statistics...",
                        ask: controller.askToClear
                    )
                }
            }
        }
    }

    private var summary: some View {
        HStack(spacing: 12) {
            tile("Apps opened", controller.statistics.totalActivationCount.formatted())
            tile("Different apps", controller.statistics.trackedAppCount.formatted())
            if let date = controller.statistics.lastUsedAt {
                tile("Last used", date.formatted(Self.timeAgo))
                    .help(date.formatted(date: .long, time: .shortened))
            }
        }
    }

    private func tile(_ title: String, _ value: String) -> some View {
        SettingsBox(padding: 14) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }
}

/// One column per day with its number on top.
private struct DayColumns: View {
    private static let height: CGFloat = 90
    /// The days are midnight in UTC.
    private static let weekday = Date.FormatStyle(timeZone: .gmt).weekday(.abbreviated)
    private static let fullDate = Date.FormatStyle(timeZone: .gmt).weekday(.wide).day().month(.wide)

    let days: [UsageStatisticsDayItem]

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(days, id: \.date, content: column)
        }
    }

    private func column(_ day: UsageStatisticsDayItem) -> some View {
        let highest = max(days.map(\.activationCount).max() ?? 0, 1)
        return VStack(spacing: 0) {
            Text(day.activationCount.formatted())
                .foregroundStyle(day.activationCount == 0 ? .secondary : .primary)
                .padding(.bottom, 4)
            UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                .fill(Color.accentColor)
                .frame(width: 24, height: Self.height * CGFloat(day.activationCount) / CGFloat(highest))
            Rectangle()
                .fill(Color.primary.opacity(0.15))
                .frame(height: 1)
            Text(day.date.formatted(Self.weekday))
                .foregroundStyle(.secondary)
                .padding(.top, 5)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .help(day.date.formatted(Self.fullDate))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.date.formatted(Self.fullDate))
        .accessibilityValue(day.activationCount.formatted())
    }
}

/// One bar per app with its number at the end.
private struct AppBars: View {
    let apps: [UsageStatisticsController.AppRow]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(apps, content: row)
        }
    }

    private func row(_ app: UsageStatisticsController.AppRow) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: app.icon)
                .resizable()
                .frame(width: 22, height: 22)
            Text(app.name)
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)
                .help(app.name)
            bar(app.count)
            Text(app.lastUsedAt.formatted(.dateTime.day().month(.abbreviated)))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func bar(_ count: Int) -> some View {
        let highest = max(apps.map(\.count).max() ?? 0, 1)
        return GeometryReader { area in
            HStack(spacing: 8) {
                UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                    .fill(Color.accentColor)
                    .frame(width: max((area.size.width - 60) * CGFloat(count) / CGFloat(highest), 2), height: 10)
                Text(count.formatted())
            }
            .frame(height: area.size.height)
        }
    }
}
