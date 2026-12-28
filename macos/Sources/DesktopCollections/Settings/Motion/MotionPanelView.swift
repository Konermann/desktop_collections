import SwiftUI

/// Sliders for each kind of movement. The settings beside them follow at once.
struct MotionPanelView: View {
    @ObservedObject var controller: MotionSettingsController
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if reducesMotion {
                Label("macOS asks for less motion, so most of this rests.", systemImage: "figure.walk.motion")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            group("Pages", [.lean, .highlight, .click, .page])
            group("Bubbles", [.follow, .place, .wave, .shine])
            HStack {
                Button("Copy Values", action: controller.copy)
                Spacer()
                Button("Reset All", action: controller.resetAll)
                    .disabled(controller.changes.isEmpty)
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 330)
    }

    private func column(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private func group(_ title: String, _ kinds: [MotionKind]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: MotionRow.spacing) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    column("Time")
                }
                column("Strength")
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.trailing, MotionRow.inset)
            SettingsBox {
                ForEach(kinds, id: \.self) { kind in
                    if kind != kinds.first {
                        SettingsDivider()
                    }
                    MotionRow(kind: kind, controller: controller)
                }
            }
        }
    }
}

private struct MotionRow: View {
    static let spacing: CGFloat = 14
    static let inset: CGFloat = 12

    let kind: MotionKind
    @ObservedObject var controller: MotionSettingsController

    var body: some View {
        let feel = controller.feel(of: kind)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(kind.title)
                Text(kind.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if controller.changes[kind] != nil {
                    Button {
                        controller.reset(kind)
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Back to the standard")
                    .accessibilityLabel("Reset \(kind.title)")
                }
            }
            .frame(height: 16)
            HStack(spacing: Self.spacing) {
                slider("Time", feel.time, in: kind.times, kind.text(time: feel.time)) { time in
                    controller.set(MotionFeel(time: time, strength: feel.strength), of: kind)
                }
                if kind.hasStrength {
                    slider("Strength", feel.strength, in: MotionKind.strengths, kind.text(strength: feel.strength)) { strength in
                        controller.set(MotionFeel(time: feel.time, strength: strength), of: kind)
                    }
                } else {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                }
            }
        }
        .padding(.horizontal, Self.inset)
        .padding(.vertical, 6)
        .leaning(1, 0)
        .rowHighlight()
    }

    private func slider(
        _ name: String,
        _ value: Double,
        in range: ClosedRange<Double>,
        _ text: String,
        _ change: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Slider(value: Binding(get: { value }, set: change), in: range)
                .controlSize(.mini)
                .labelsHidden()
                .accessibilityLabel("\(kind.title), \(name)")
                .accessibilityValue(text)
            Text(text)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }
}

extension MotionKind {
    var title: String {
        switch self {
        case .lean: "Leaning"
        case .highlight: "Highlights"
        case .click: "Clicks"
        case .page: "Appearing"
        case .follow: "Following"
        case .place: "New places"
        case .wave: "Waves"
        case .shine: "Shine"
        }
    }

    var explanation: String {
        switch self {
        case .lean: "toward the pointer"
        case .highlight: "below the pointer"
        case .click: "how buttons give way"
        case .page: "new pages and charts"
        case .follow: "the pointer and each other"
        case .place: "for apps and bubbles"
        case .wave: "around the bubbles"
        case .shine: "on their edges"
        }
    }

    func text(time: Double) -> String {
        String(format: time < 3 ? "%.2f s" : "%.1f s", time)
    }

    func text(strength: Double) -> String {
        "\(Int((strength * 100).rounded()))%"
    }
}
