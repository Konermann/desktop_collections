import SwiftUI

struct SwitcherPage: View {
    private static let halves = [GridItem(.flexible(), spacing: 24, alignment: .top), GridItem(.flexible(), alignment: .top)]

    @ObservedObject var model: SwitcherPageModel

    var body: some View {
        SettingsPage {
            quickAccess
            behavior
            icons
        }
    }

    private var quickAccess: some View {
        SettingsSection("Quick Access", note: "Apps that you need in every collection.") {
            HStack(spacing: 12) {
                ForEach([SwitcherEverywhereAppsDisplayMode.separateTopRow, .mergedIntoCollections, .hidden], id: \.self) { mode in
                    PictureCard(title: mode.title, scene: .quickAccess(mode), isChosen: mode == model.state.quickAccessMode) {
                        model.preview.point(at: .quickAccess(mode), isPointedAt: $0)
                    } choose: {
                        model.setQuickAccessMode(mode)
                    }
                    .accessibilityHint(mode.help)
                }
            }
        }
    }

    private var behavior: some View {
        SettingsSection("Behavior") {
            LazyVGrid(columns: Self.halves, alignment: .leading, spacing: 18) {
                choice(.searchesAllCollections)
                choice(.staysOnDesktop)
                choice(.opensMissingWindow)
                // The other modes have nothing to connect.
                if model.state.quickAccessMode == .separateTopRow {
                    choice(.connectsSameApp)
                }
            }
        }
    }

    private var icons: some View {
        SettingsSection("Icons") {
            LazyVGrid(columns: Self.halves, alignment: .leading, spacing: 18) {
                VStack(spacing: 8) {
                    choice(.fitsIcons)
                    range(.fitToSpace, model.state.fitRange, isEnabled: isOn(.fitsIcons))
                }
                VStack(spacing: 8) {
                    choice(.enlargesOftenUsedApps)
                    range(.usage, model.state.usageRange, isEnabled: isOn(.enlargesOftenUsedApps))
                }
            }
            if let sizes = model.state.iconSizes {
                SettingsBox {
                    IconSizes(sizes: sizes)
                }
            }
        }
    }

    private func isOn(_ option: SwitcherOption) -> Bool {
        model.state.optionsThatAreOn.contains(option)
    }

    private func choice(_ option: SwitcherOption) -> some View {
        PictureChoice(
            question: option.question,
            answers: [true, false],
            chosen: isOn(option),
            title: option.answer,
            scene: { .option(option, isOn: $0) },
            help: option.help,
            point: { model.preview.point(at: .option(option, isOn: $0), isPointedAt: $1) },
            choose: { model.set(option, isOn: $0) }
        )
    }

    private func range(_ purpose: SwitcherIconSizingPurpose, _ range: SwitcherIconSizeRange, isEnabled: Bool) -> some View {
        HStack(spacing: 10) {
            SwitcherIconSizeRangeControl(purpose: purpose, range: range) {
                model.setIconSizeRange($0, for: purpose, isFinal: $1)
            }
            .frame(height: 30)
            Text(range.text)
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .trailing)
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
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
