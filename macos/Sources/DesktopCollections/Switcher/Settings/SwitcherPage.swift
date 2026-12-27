import SwiftUI

struct SwitcherPage: View {
    @ObservedObject var model: SwitcherPageModel

    var body: some View {
        GeometryReader { page in
            VStack(spacing: 0) {
                PreviewBox(preview: model.preview, height: min(290, page.size.height * 0.44))
                SettingsPage {
                    quickAccess
                    icons
                    searchAndWindows
                    apps("Only in search", note: "These apps show up when you type their name, or where they have a window.",
                         model.state.searchOnlyApps, in: .searchOnly)
                    apps("Hidden apps", note: "The switcher never shows these apps.",
                         model.state.hiddenApps, in: .hidden)
                }
            }
        }
    }

    private var quickAccess: some View {
        SettingsSection("Quick Access", note: "Apps that you need in every collection.") {
            HStack(spacing: 12) {
                ForEach([SwitcherEverywhereAppsDisplayMode.separateTopRow, .mergedIntoCollections, .hidden], id: \.self) {
                    quickAccessButton($0)
                }
            }
            AppGridView(
                apps: model.state.quickAccessApps,
                controller: model.appSettings,
                place: .quickAccess,
                openID: $model.openAppID
            )
            // The other modes have nothing to connect.
            if model.state.quickAccessMode == .separateTopRow {
                SettingsBox {
                    optionRow(.connectsSameApp)
                }
            }
        }
    }

    private func quickAccessButton(_ mode: SwitcherEverywhereAppsDisplayMode) -> some View {
        let isChosen = mode == model.state.quickAccessMode
        let shape = RoundedRectangle(cornerRadius: SettingsStyle.boxRadius, style: .continuous)
        return Button {
            model.setQuickAccessMode(mode)
        } label: {
            VStack(spacing: 8) {
                QuickAccessPicture(mode: mode)
                Text(mode.title)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color(nsColor: SettingsStyle.boxColor), in: shape)
            .overlay(shape.strokeBorder(Color.accentColor, lineWidth: isChosen ? 2 : 0))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onPointing { model.preview.point(at: .quickAccess(mode), isPointedAt: $0) }
        .accessibilityHint(mode.help)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var icons: some View {
        SettingsSection("Icons") {
            SettingsBox {
                optionRow(.fitsIcons)
                rangeRow(.fitToSpace, model.state.fitRange, isEnabled: isOn(.fitsIcons))
                SettingsDivider()
                optionRow(.enlargesOftenUsedApps)
                rangeRow(.usage, model.state.usageRange, isEnabled: isOn(.enlargesOftenUsedApps))
                if let sizes = model.state.iconSizes {
                    SettingsDivider()
                    IconSizes(sizes: sizes)
                }
            }
        }
    }

    private var searchAndWindows: some View {
        SettingsSection("Search and windows") {
            SettingsBox {
                optionRow(.searchesAllCollections)
                SettingsDivider()
                optionRow(.staysOnDesktop)
                SettingsDivider()
                optionRow(.opensMissingWindow)
            }
        }
    }

    private func isOn(_ option: SwitcherOption) -> Bool {
        model.state.optionsThatAreOn.contains(option)
    }

    private func optionRow(_ option: SwitcherOption) -> some View {
        SettingsSwitch(title: option.title, isOn: isOn(option)) { model.set(option, isOn: $0) }
            .modifier(PreviewedRow { model.preview.point(at: .option(option), isPointedAt: $0) })
            .accessibilityHint(option.help)
    }

    private func rangeRow(
        _ purpose: SwitcherIconSizingPurpose,
        _ range: SwitcherIconSizeRange,
        isEnabled: Bool
    ) -> some View {
        HStack(spacing: 12) {
            SwitcherIconSizeRangeControl(purpose: purpose, range: range) {
                model.setIconSizeRange($0, for: purpose, isFinal: $1)
            }
            .frame(height: 30)
            Text(range.text)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 104, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
    }

    private func apps(_ title: String, note: String, _ apps: [SettingsApp], in place: AppPlace) -> some View {
        SettingsSection(title, note: note) {
            AppGridView(apps: apps, controller: model.appSettings, place: place, openID: $model.openAppID)
        }
    }
}

private struct PreviewBox: View {
    private static let color = NSColor(name: nil) { appearance in
        NSColor(white: appearance.isDark ? 0.1 : 0.97, alpha: 1)
    }

    @ObservedObject var preview: SwitcherPreviewModel
    let height: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(spacing: 8) {
            SwitcherPreview(renderer: preview.renderer, variant: preview.variant, revision: preview.revision)
                .padding(10)
                .frame(height: height)
                .background(Color(nsColor: Self.color), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.1)))
            Text(preview.help)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, SettingsStyle.pageInset)
        .padding(.vertical, 12)
    }
}

/// Lights up the option that the preview shows right now.
private struct PreviewedRow: ViewModifier {
    let point: (Bool) -> Void
    @State private var isPointedAt = false

    func body(content: Content) -> some View {
        content
            .background(Color.accentColor.opacity(isPointedAt ? 0.14 : 0))
            .contentShape(Rectangle())
            .onPointing {
                isPointedAt = $0
                point($0)
            }
    }
}

/// A small drawing of the switcher with the apps of Quick Access in the accent color.
private struct QuickAccessPicture: View {
    let mode: SwitcherEverywhereAppsDisplayMode

    var body: some View {
        VStack(spacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 4) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, isQuickAccess in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(isQuickAccess ? Color.accentColor : Color.primary.opacity(0.25))
                            .frame(width: 12, height: 12)
                    }
                }
            }
        }
        .frame(width: 96, height: 56)
        .accessibilityHidden(true)
    }

    private var rows: [[Bool]] {
        switch mode {
        case .separateTopRow: [[true, true, true], [false, false, false, false, false], [false, false, false]]
        case .mergedIntoCollections: [[false, false, false, false, true, true, true], [false, false, true, true, true]]
        case .hidden: [[false, false, false, false, false], [false, false, false]]
        }
    }
}

/// Icons that are exactly as large as in the switcher.
private struct IconSizes: View {
    private static let largestDrawnSize: CGFloat = 170

    let sizes: SwitcherIconSizePreview

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(["As large as in the switcher", sizes.place].compactMap { $0 }.joined(separator: " for ") + ".")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(alignment: .lastTextBaseline, spacing: 0) {
                if sizes.rarelyUsed == sizes.oftenUsed {
                    icon(sizes.normal, "All apps")
                } else {
                    icon(sizes.rarelyUsed, "Rarely used")
                    icon(sizes.normal, "Sometimes used")
                    icon(sizes.oftenUsed, "Often used")
                }
            }
        }
        .padding(14)
    }

    private func icon(_ size: CGFloat, _ title: String) -> some View {
        let drawnSize = min(size, Self.largestDrawnSize)
        return VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: drawnSize, height: drawnSize)
                .accessibilityHidden(true)
            Text("\(title), \(Int(size.rounded())) pt" + (drawnSize < size ? " (shown smaller)" : ""))
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
