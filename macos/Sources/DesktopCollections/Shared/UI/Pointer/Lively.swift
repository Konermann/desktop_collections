import SwiftUI

/// Lets a view lean a little toward the pointer while it is there. It goes back when the pointer leaves.
private struct Leaning: ViewModifier {
    /// How far it goes at most.
    let reach: CGSize
    @State private var size = CGSize.zero
    @State private var lean = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            // Moves the finished picture. Moving the views with "offset" costs five times as much, because AppKit then looks
            // for the right cursor again each time.
            .transformEffect(CGAffineTransform(translationX: lean.width, y: lean.height))
            .background(GeometryReader { area in
                Color.clear
                    .onAppear { size = area.size }
                    .onChange(of: area.size) { size = $0 }
            })
            // The area for the pointer stays where it is.
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let place) = phase, isEnabled, !reducesMotion, size.width > 0, size.height > 0 {
                    let strength = Motion[.lean].strength
                    lean = CGSize(
                        width: Self.wholePixels(Motion.lean(at: 2 * place.x / size.width - 1) * reach.width * strength),
                        height: Self.wholePixels(Motion.lean(at: 2 * place.y / size.height - 1) * reach.height * strength)
                    )
                } else {
                    lean = .zero
                }
            }
            .animation(Motion.follow(.lean), value: lean)
    }

    /// Text that rests between two pixels would be blurred.
    private static func wholePixels(_ way: Double) -> Double {
        (way * 2).rounded() / 2
    }
}

extension View {
    func leaning(_ width: CGFloat, _ height: CGFloat) -> some View {
        modifier(Leaning(reach: CGSize(width: width, height: height)))
    }
}

/// Makes an area a bit lighter while the pointer is on it.
private struct LighterUnderPointer<Outline: Shape>: ViewModifier {
    let outline: Outline
    let color: Color
    @State private var isPointedAt = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .overlay(outline.fill(color.opacity(isPointedAt && isEnabled ? min(0.12 * Motion[.highlight].strength, 1) : 0)).allowsHitTesting(false))
            .onHover { isPointedAt = $0 }
            .animation(Motion.follow(.highlight), value: isPointedAt)
    }
}

extension View {
    func lighterUnderPointer(_ outline: some Shape, color: Color = .accentColor) -> some View {
        modifier(LighterUnderPointer(outline: outline, color: color))
    }
}

// MARK: - Buttons

/// The usual button of the settings.
struct LivelyButtonStyle: ButtonStyle {
    /// The one that most people want.
    var isMain = false

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, isMain: isMain)
    }

    private struct Label: View {
        let configuration: Configuration
        let isMain: Bool
        @State private var isPointedAt = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            let isLit = isEnabled && (isPointedAt || configuration.isPressed)
            configuration.label
                .lineLimit(1)
                .foregroundStyle(isMain ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .frame(minHeight: 24)
                .background {
                    if isMain {
                        shape.fill(Color.accentColor)
                        shape.fill(Color.white.opacity(isLit ? 0.14 : 0))
                    } else {
                        shape.fill(Color.primary.opacity(0.08))
                        shape.fill(Color.accentColor.opacity(isLit ? 0.2 : 0))
                    }
                }
                .opacity(isEnabled ? 1 : 0.4)
                .modifier(GivingWay(isPressed: configuration.isPressed))
                .onHover { isPointedAt = $0 }
                .animation(Motion.follow(.highlight), value: isPointedAt)
        }
    }
}

/// A symbol without a button around it. It turns blue under the pointer.
struct LivelySymbolStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration)
    }

    private struct Label: View {
        let configuration: Configuration
        @State private var isPointedAt = false

        var body: some View {
            configuration.label
                .foregroundStyle(isPointedAt ? Color.accentColor : Color.secondary)
                .padding(4)
                .background(Color.accentColor.opacity(isPointedAt ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .modifier(GivingWay(isPressed: configuration.isPressed))
                .onHover { isPointedAt = $0 }
                .animation(Motion.follow(.highlight), value: isPointedAt)
                .padding(-4)
        }
    }
}

/// For buttons that draw themselves.
struct GivingWayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(GivingWay(isPressed: configuration.isPressed))
    }
}

/// For whole rows. Moving one would look strange.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
    }
}

/// Leans toward the pointer, and sinks a little while it is pressed.
struct GivingWay: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reducesMotion ? max(1 - 0.025 * Motion[.click].strength, 0.5) : 1)
            .animation(Motion.follow(.click), value: isPressed)
            .leaning(1.5, 1)
    }
}

extension ButtonStyle where Self == LivelyButtonStyle {
    static var lively: LivelyButtonStyle { LivelyButtonStyle() }
    static var livelyMain: LivelyButtonStyle { LivelyButtonStyle(isMain: true) }
}

extension ButtonStyle where Self == LivelySymbolStyle {
    static var livelySymbol: LivelySymbolStyle { LivelySymbolStyle() }
}

extension ButtonStyle where Self == GivingWayButtonStyle {
    static var givingWay: GivingWayButtonStyle { GivingWayButtonStyle() }
}

extension ButtonStyle where Self == RowButtonStyle {
    static var row: RowButtonStyle { RowButtonStyle() }
}
