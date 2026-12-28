import SwiftUI

/// The colors of everything that cannot be undone. Text and areas need different ones to be easy to read.
enum DangerColor {
    static let text = NSColor(name: nil) { $0.isDark ? hex(0xff5c60) : hex(0xd70015) }
    static let area = NSColor(name: nil) { $0.isDark ? hex(0xd5363b) : hex(0xcf222e) }

    private static func hex(_ value: Int) -> NSColor {
        func part(_ shift: Int) -> CGFloat {
            CGFloat(value >> shift & 0xff) / 255
        }
        return NSColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1)
    }
}

/// A button for something that cannot be undone: red text on a page, and red all over as soon as the pointer is on it.
struct DangerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration)
    }

    private struct Label: View {
        let configuration: Configuration
        @State private var isPointedAt = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            let isRed = isEnabled && (isPointedAt || configuration.isPressed)
            configuration.label
                .lineLimit(1)
                .fontWeight(.medium)
                .foregroundStyle(isRed ? Color.white : Color(nsColor: DangerColor.text))
                .padding(.horizontal, 10)
                .frame(minHeight: 24)
                .background(isRed ? Color(nsColor: DangerColor.area) : Color.primary.opacity(0.05), in: shape)
                .overlay(shape.strokeBorder(Color(nsColor: DangerColor.text).opacity(isRed ? 0 : 0.35)))
                .overlay(shape.fill(Color.black.opacity(configuration.isPressed ? 0.18 : 0)))
                .opacity(isEnabled ? 1 : 0.4)
                .modifier(GivingWay(isPressed: configuration.isPressed))
                .onHover { isPointedAt = $0 }
                .animation(.easeOut(duration: 0.12), value: isPointedAt)
        }
    }
}

extension ButtonStyle where Self == DangerButtonStyle {
    static var danger: DangerButtonStyle {
        DangerButtonStyle()
    }
}

/// A button in a question about losses. All of them have the same size, and the dangerous ones are red from the beginning.
struct AnswerButtonStyle: ButtonStyle {
    let isDangerous: Bool

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, isDangerous: isDangerous)
    }

    private struct Label: View {
        let configuration: Configuration
        let isDangerous: Bool
        @State private var isPointedAt = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            let tint = configuration.isPressed ? 0.16 : isPointedAt ? 0.07 : 0
            configuration.label
                .lineLimit(1)
                .fontWeight(.medium)
                .foregroundStyle(isDangerous ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(isDangerous ? Color(nsColor: DangerColor.area) : Color.primary.opacity(0.08), in: shape)
                .overlay(shape.fill((isDangerous ? Color.black : Color.primary).opacity(isEnabled ? tint : 0)))
                .pointerLight(shape, color: isDangerous ? .white : .controlAccentColor)
                .opacity(isEnabled ? 1 : 0.4)
                .modifier(GivingWay(isPressed: configuration.isPressed))
                .onHover { isPointedAt = $0 }
                .animation(.easeOut(duration: 0.12), value: isPointedAt)
        }
    }
}

/// Keeps everything that cannot be undone away from the other options of a page.
struct DangerZone<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SettingsStyle.boxRadius, style: .continuous)
        SettingsSection("Danger zone") {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rowGroup()
            .overlay(shape.strokeBorder(Color(nsColor: DangerColor.text).opacity(0.45)))
            .pointerLight(shape, color: DangerColor.text)
        }
    }
}

/// What a dangerous button does, and the button.
struct DangerRow: View {
    let title: String
    let detail: String
    let button: String
    let ask: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            Button(button, action: ask)
                .buttonStyle(.danger)
                .fixedSize()
                .accessibilityHint(detail)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .leaning(2, 1)
        .rowHighlight(Color(nsColor: DangerColor.text).opacity(0.7))
    }
}
