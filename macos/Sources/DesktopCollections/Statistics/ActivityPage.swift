import Combine
import SwiftUI

/// Everything that the journal can tell. A click on anything in a chart shows only what belongs to it.
struct ActivityPage: View {
    @ObservedObject var controller: UsageStatisticsController
    @StateObject private var pointer = ActivityPointer()

    var body: some View {
        VStack(spacing: 0) {
            if !controller.isEmpty {
                ActivityFilterBar(controller: controller)
                Divider()
            }
            SettingsPage {
                if controller.isEmpty {
                    Text("Nothing here yet. Open some apps with the switcher.").foregroundStyle(.secondary)
                } else {
                    DaysChart(controller: controller)
                    HoursChart(controller: controller)
                    HStack(alignment: .top, spacing: 20) {
                        AppsChart(controller: controller, pointer: pointer)
                        RingChart(controller: controller, pointer: pointer)
                    }
                }
                recording
                if !controller.isEmpty {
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
    }

    private var recording: some View {
        SettingsSection(
            "Recording",
            note: "With the hour, the collection and the app before. All of it stays on this Mac, for a year at most, and decides which icons are larger."
        ) {
            SettingsBox {
                SettingsSwitch(
                    title: "Remember which apps you open",
                    isOn: controller.isRecording,
                    change: controller.setRecording
                )
            }
        }
    }
}

/// The app under the pointer, in the list and in the round picture at the same time.
final class ActivityPointer: ObservableObject {
    @Published private(set) var app: ActivityKey?
    /// While the page scrolls, a new app is below the pointer all the time. Only the last one counts.
    private var latest: ActivityKey?
    private var scrolling: AnyCancellable?

    init() {
        scrolling = Scrolling.shared.changes.dropFirst().sink { [weak self] isScrolling in
            self?.show(isScrolling ? nil : self?.latest)
        }
    }

    func enter(_ app: ActivityKey?) {
        latest = app
        if !Scrolling.shared.isActive {
            show(app)
        }
    }

    func leave(_ app: ActivityKey) {
        if latest == app {
            enter(nil)
        }
    }

    private func show(_ app: ActivityKey?) {
        if self.app != app {
            self.app = app
        }
    }
}

// MARK: - Filters

/// Which part of the past the page shows, as controls and as a sentence.
private struct ActivityFilterBar: View {
    @ObservedObject var controller: UsageStatisticsController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FlowLayout {
                Picker("Time", selection: $controller.filter.span) {
                    Text("7 Days").tag(ActivityFilter.Span.week)
                    Text("30 Days").tag(ActivityFilter.Span.month)
                    Text("All Time").tag(ActivityFilter.Span.all)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .padding(.trailing, 6)
                if controller.collections.count > 1 {
                    ForEach(controller.collections, content: collectionChip)
                }
                ForEach(choices, id: \.self, content: choiceChip)
            }
            VStack(alignment: .leading, spacing: 3) {
                sentence
                if let limit = controller.limit {
                    Text(limit).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, SettingsStyle.pageInset)
        .padding(.vertical, 14)
        .onChange(of: controller.filter.span) { _ in
            controller.filter.days = nil
        }
    }

    private var sentence: some View {
        controller.sentence.reduce(Text("")) { text, part in
            text + Text(part.text)
                .foregroundColor(part.isImportant ? .primary : .secondary)
                .fontWeight(part.isImportant ? .semibold : .regular)
        }
        .font(.title3)
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
    }

    private func collectionChip(_ collection: UsageStatisticsController.Collection) -> some View {
        let isOn = controller.filter.collection == collection.id
        return BubbleChip(title: collection.name, color: collection.color, isOn: isOn) {
            controller.filter.collection = isOn ? nil : collection.id
        }
        .help(isOn ? "Show all collections" : "Show only \(collection.name)")
    }

    /// Something that was chosen in a chart.
    private enum Choice: Hashable {
        case app, days, time
    }

    private var choices: [Choice] {
        let filter = controller.filter
        return [
            filter.app == nil ? nil : .app,
            filter.days == nil ? nil : .days,
            filter.weekday == nil && filter.hour == nil ? nil : .time
        ].compactMap { $0 }
    }

    private func choiceChip(_ choice: Choice) -> some View {
        let filter = controller.filter
        let title = switch choice {
        case .app: filter.app.map(controller.name) ?? ""
        case .days: filter.days.map(controller.words.name) ?? ""
        case .time: controller.words.time(weekday: filter.weekday, hour: filter.hour) ?? ""
        }
        return Button {
            switch choice {
            case .app: controller.filter.app = nil
            case .days: controller.filter.days = nil
            case .time: (controller.filter.weekday, controller.filter.hour) = (nil, nil)
            }
        } label: {
            HStack(spacing: 5) {
                Text(title.prefix(1).uppercased() + title.dropFirst()).lineLimit(1)
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .frame(height: 27)
            .background(Color.accentColor, in: Capsule())
            .lighterUnderPointer(Capsule(), color: .white)
        }
        .buttonStyle(.givingWay)
        .help("Remove this filter")
    }
}

// MARK: - Apps

/// The most used apps. The bars have the colors of the collections.
private struct AppsChart: View {
    private static let shortest = 8

    @ObservedObject var controller: UsageStatisticsController
    /// Only the parts that show the app under it follow it, because the list can be long.
    let pointer: ActivityPointer
    @State private var showsAll = false

    var body: some View {
        let apps = controller.summary.apps
        let highest = max(apps.first?.total ?? 1, 1)
        SettingsSection("Apps") {
            AppsNote(controller: controller, pointer: pointer)
            SettingsBox(padding: 6) {
                LazyVStack(spacing: 0) {
                    ForEach(showsAll ? apps : Array(apps.prefix(Self.shortest)), id: \.key) { app in
                        AppRow(controller: controller, pointer: pointer, app: app, highest: highest)
                    }
                }
                if apps.count > Self.shortest {
                    Button(showsAll ? "Show Fewer" : "Show All \(apps.count) Apps") {
                        showsAll.toggle()
                    }
                    .buttonStyle(.link)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                }
                if apps.isEmpty {
                    Text("No apps in this time.").foregroundStyle(.secondary).padding(8)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(Motion.follow(.page), value: apps)
    }
}

private struct AppsNote: View {
    @ObservedObject var controller: UsageStatisticsController
    @ObservedObject var pointer: ActivityPointer

    var body: some View {
        SectionNote(text: text)
    }

    private var text: String {
        let apps = controller.summary.apps
        if let key = pointer.app ?? controller.filter.app, let app = apps.first(where: { $0.key == key }) {
            return controller.describe(app.counts)
        }
        return apps.count == 1 ? "One app" : "\(apps.count.formatted()) different ones"
    }
}

private struct AppRow: View {
    let controller: UsageStatisticsController
    let pointer: ActivityPointer
    let app: ActivitySummary.App
    let highest: Int
    @State private var isPointedAt = false

    var body: some View {
        let chosen = controller.filter.app
        let isChosen = chosen == app.key
        Button {
            controller.filter.app = isChosen ? nil : app.key
        } label: {
            HStack(spacing: 8) {
                Image(nsImage: controller.apps[app.key]?.icon ?? NSImage())
                    .resizable()
                    .frame(width: 22, height: 22)
                Text(controller.name(of: app.key))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(-1)
                CountBar(segments: controller.segments(app.counts), share: Double(app.total) / Double(highest))
                    .frame(width: 110, height: 10)
                // The widest number makes all bars start at the same place.
                Text(highest.formatted())
                    .hidden()
                    .frame(minWidth: 26, alignment: .trailing)
                    .overlay(alignment: .trailing) { Text(app.total.formatted()).fixedSize() }
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .opacity(chosen != nil && !isChosen && !isPointedAt ? 0.45 : 1)
        }
        .buttonStyle(.row)
        .background(
            Color.accentColor.opacity(isChosen ? 0.22 : isPointedAt ? min(0.09 * Motion[.highlight].strength, 1) : 0),
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .onHover { $0 ? pointer.enter(app.key) : pointer.leave(app.key) }
        .onReceive(pointer.$app) { isPointedAt = $0 == app.key }
        .animation(Motion.follow(.highlight), value: isPointedAt)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A bar with one part for each collection.
private struct CountBar: View {
    let segments: [UsageStatisticsController.Segment]
    let share: Double

    var body: some View {
        Canvas { context, size in
            let gaps = CGFloat(max(segments.count - 1, 0)) * 2
            let width = max(size.width * share, 3 + gaps)
            let total = CGFloat(max(segments.map(\.count).reduce(0, +), 1))
            context.clip(to: UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                .path(in: CGRect(x: 0, y: 0, width: width, height: size.height)))
            var start = CGFloat(0)
            for segment in segments {
                let part = max((width - gaps) * CGFloat(segment.count) / total, 1)
                context.fill(Path(CGRect(x: start, y: 0, width: part, height: size.height)), with: .color(segment.color))
                start += part + 2
            }
        }
        .accessibilityHidden(true)
    }
}
