import AppKit
import Foundation

final class UsageStatisticsController: NSObject {
    private unowned let app: AppCoordinator
    private weak var trackingSwitch: NSSwitch?
    private weak var visualizationStack: NSStackView?

    init(app: AppCoordinator) {
        self.app = app
    }

    func makeStatisticsTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("Usage Statistics"))

        let controls = horizontalRow()
        let trackingSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleUsageTracking(_:))
        )
        trackingSwitch.toolTip = "Counts how often Desktop Collections opens each app for you. The counts stay on this Mac and are used to size the icons."
        self.trackingSwitch = trackingSwitch
        controls.addArrangedSubview(trackingSwitch)

        let trackingLabel = copyableLabel("Record App Usage Locally")
        trackingLabel.toolTip = trackingSwitch.toolTip
        controls.addArrangedSubview(trackingLabel)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        controls.addArrangedSubview(spacer)

        let refreshButton = toolbarButton(
            symbol: "arrow.clockwise",
            toolTip: "Refresh the statistics shown below.",
            action: #selector(refreshStatistics(_:))
        )
        controls.addArrangedSubview(refreshButton)

        let clearButton = NSButton(
            title: "Clear Statistics",
            target: self,
            action: #selector(confirmClearStatistics(_:))
        )
        clearButton.bezelStyle = .rounded
        clearButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Clear Statistics")
        clearButton.imagePosition = .imageLeading
        clearButton.toolTip = "Permanently delete all locally stored app usage statistics."
        controls.addArrangedSubview(clearButton)
        stack.addArrangedSubview(controls)
        controls.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let separator = NSBox()
        separator.boxType = .separator
        stack.addArrangedSubview(separator)
        separator.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let visualizationStack = intrinsicHeightVerticalStack(spacing: 12)
        self.visualizationStack = visualizationStack
        stack.addArrangedSubview(visualizationStack)
        visualizationStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        refreshControls()
        return makeTabContainer(stack)
    }

    func refreshControls() {
        trackingSwitch?.state = app.switcherCoordinator.usageController.isTrackingEnabled ? .on : .off
        rebuildVisualizations()
    }

    @objc private func toggleUsageTracking(_ sender: NSSwitch) {
        let isEnabled = sender.state == .on
        app.settingsService.setSwitcherUsageTrackingEnabled(isEnabled)
        app.saveSettings()
        if !isEnabled {
            app.switcherCoordinator.usageController.flush()
        }
        app.setStatus(isEnabled ? "Local usage recording enabled." : "Local usage recording disabled.")
    }

    @objc private func refreshStatistics(_ sender: Any?) {
        refreshControls()
        app.setStatus("Usage statistics refreshed.")
    }

    @objc private func confirmClearStatistics(_ sender: Any?) {
        guard let window = app.window else {
            return
        }

        let alert = NSAlert()
        alert.messageText = "Clear Usage Statistics?"
        alert.informativeText = "This permanently removes all locally stored usage totals and recent daily activity."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn,
                  let self else {
                return
            }
            self.app.switcherCoordinator.usageController.clearStatistics()
            self.refreshControls()
            self.app.setStatus("Usage statistics cleared.")
        }
    }

    private func rebuildVisualizations() {
        guard let visualizationStack else {
            return
        }
        for view in visualizationStack.arrangedSubviews {
            visualizationStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let snapshot = app.switcherCoordinator.usageController.statisticsSnapshot(
            displayNamesByRawKey: currentDisplayNamesByAppID()
        )
        visualizationStack.addArrangedSubview(makeSummary(snapshot))

        if snapshot.topApps.isEmpty {
            let emptyLabel = copyableLabel("No app usage has been recorded yet.")
            emptyLabel.textColor = .secondaryLabelColor
            visualizationStack.addArrangedSubview(emptyLabel)
        } else {
            visualizationStack.addArrangedSubview(sectionTitle("Most Used Apps"))
            visualizationStack.addArrangedSubview(makeAppBars(snapshot.topApps))
        }

        visualizationStack.addArrangedSubview(sectionTitle("Recent Activity"))
        visualizationStack.addArrangedSubview(makeDailyBars(snapshot.recentDays.suffix(7)))
        app.settingsWindowCoordinator.scheduleSettingsTabLayout()
    }

    private func makeSummary(_ snapshot: UsageStatisticsSnapshot) -> NSView {
        let row = horizontalRow()
        row.spacing = 28
        row.addArrangedSubview(summaryMetric("Apps Opened", value: snapshot.totalActivationCount.formatted()))
        row.addArrangedSubview(summaryMetric("Tracked Apps", value: snapshot.trackedAppCount.formatted()))
        row.addArrangedSubview(summaryMetric(
            "Last Used",
            value: snapshot.lastUsedAt.map(Self.dateTimeFormatter.string) ?? "Never"
        ))
        return row
    }

    private func summaryMetric(_ title: String, value: String) -> NSView {
        let stack = intrinsicHeightVerticalStack(spacing: 2)
        let valueLabel = copyableLabel(value)
        valueLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        let titleLabel = copyableLabel(title)
        titleLabel.font = .systemFont(ofSize: 11)
        titleLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(valueLabel)
        stack.addArrangedSubview(titleLabel)
        return stack
    }

    private func makeAppBars(_ items: [UsageStatisticsAppItem]) -> NSView {
        let stack = intrinsicHeightVerticalStack(spacing: 7)
        let maximum = max(items.map(\.activationCount).max() ?? 1, 1)
        for item in items {
            stack.addArrangedSubview(barRow(
                label: item.displayName,
                value: item.activationCount,
                maximum: maximum,
                detail: Self.lastUsedFormatter.string(from: item.lastUsedAt)
            ))
        }
        return stack
    }

    private func makeDailyBars(_ items: ArraySlice<UsageStatisticsDayItem>) -> NSView {
        let stack = intrinsicHeightVerticalStack(spacing: 7)
        let maximum = max(items.map(\.activationCount).max() ?? 1, 1)
        for item in items {
            stack.addArrangedSubview(barRow(
                label: Self.weekdayFormatter.string(from: item.date),
                value: item.activationCount,
                maximum: maximum,
                detail: Self.shortDateFormatter.string(from: item.date)
            ))
        }
        return stack
    }

    private func barRow(label: String, value: Int, maximum: Int, detail: String) -> NSView {
        let row = horizontalRow()
        let nameLabel = copyableLabel(label)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.toolTip = label
        nameLabel.widthAnchor.constraint(equalToConstant: 180).isActive = true
        row.addArrangedSubview(nameLabel)

        let progress = NSProgressIndicator()
        progress.style = .bar
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = Double(max(maximum, 1))
        progress.doubleValue = Double(value)
        progress.widthAnchor.constraint(equalToConstant: 360).isActive = true
        progress.toolTip = "Opened \(value) time\(value == 1 ? "" : "s")"
        row.addArrangedSubview(progress)

        let countLabel = copyableLabel(value.formatted())
        countLabel.alignment = .right
        countLabel.widthAnchor.constraint(equalToConstant: 58).isActive = true
        row.addArrangedSubview(countLabel)

        let detailLabel = copyableLabel(detail)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.widthAnchor.constraint(equalToConstant: 90).isActive = true
        row.addArrangedSubview(detailLabel)
        return row
    }

    private func currentDisplayNamesByAppID() -> [String: String] {
        var names: [String: String] = [:]
        for entry in (app.settings.switcherCollectionApps ?? [:]).values.joined() {
            names[entry.id] = app.switcherCoordinator.appIdentityLookupController.switcherDisplayName(for: entry)
        }
        for entry in app.settings.switcherWindowPerCollectionApps ?? [] {
            names[entry.id] = app.switcherCoordinator.appIdentityLookupController.switcherDisplayName(for: entry)
        }
        for entry in app.settings.switcherBlocklist ?? [] {
            let knownApp = SwitcherKnownApp(id: entry.id, name: entry.name)
            names[entry.id] = app.switcherCoordinator.appIdentityLookupController.switcherDisplayName(for: knownApp)
        }
        return names
    }

    private func toolbarButton(symbol: String, toolTip: String, action: Selector) -> NSButton {
        let button = DesktopCollectionsButton(title: "", target: self, action: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)
        button.imagePosition = .imageOnly
        button.bezelStyle = .texturedRounded
        button.toolTip = toolTip
        button.widthAnchor.constraint(equalToConstant: 30).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return button
    }

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let lastUsedFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd MMM"
        return formatter
    }()

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd MMM"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()
}
