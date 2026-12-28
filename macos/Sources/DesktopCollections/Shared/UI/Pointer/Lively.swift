import SwiftUI

/// Lets a view lean a little toward the pointer while it is there. It swings back when the pointer leaves.
private struct Leaning: ViewModifier {
    /// How far it goes at most.
    let reach: CGSize
    /// By how many degrees it turns to face the pointer. Text gets a bit softer by that.
    let turn: Double
    @State private var size = CGSize.zero
    @State private var lean = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        turned(content)
            // Moves the finished picture. Moving the views with "offset" costs five times as much, because AppKit then looks
            // for the right cursor again each time.
            .transformEffect(CGAffineTransform(translationX: lean.width * reach.width, y: lean.height * reach.height))
            .background(GeometryReader { area in
                Color.clear
                    .onAppear { size = area.size }
                    .onChange(of: area.size) { size = $0 }
            })
            // The area for the pointer stays where it is.
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let place) = phase, isEnabled, !reducesMotion, size.width > 0, size.height > 0 {
                    lean = CGSize(width: Self.part(place.x / size.width), height: Self.part(place.y / size.height))
                } else {
                    lean = .zero
                }
            }
            .animation(.interpolatingSpring(mass: 1, stiffness: 260, damping: 17), value: lean)
    }

    @ViewBuilder
    private func turned(_ content: Content) -> some View {
        if turn == 0 {
            content
        } else {
            content
                .rotation3DEffect(.degrees(turn * lean.width), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .rotation3DEffect(.degrees(-turn * lean.height), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
        }
    }

    /// From -1 at one end to 1 at the other, in so few steps that text always ends on whole pixels.
    private static func part(_ place: CGFloat) -> CGFloat {
        (min(max(2 * place - 1, -1), 1) * 4).rounded() / 4
    }
}

extension View {
    func leaning(_ width: CGFloat, _ height: CGFloat, turn: Double = 0) -> some View {
        modifier(Leaning(reach: CGSize(width: width, height: height), turn: turn))
    }
}

// MARK: - Rows

/// The row of a box under the pointer. Its highlight slides from one row to the next.
final class PointedRow: ObservableObject {
    @Published private(set) var row: UUID?
    private var leaving: DispatchWorkItem?

    func enter(_ row: UUID) {
        leaving?.cancel()
        self.row = row
    }

    /// There is a line between two rows. The highlight waits for the next one instead of starting anew.
    func leave(_ row: UUID) {
        guard self.row == row else {
            return
        }
        leaving?.cancel()
        let leaving = DispatchWorkItem { [weak self] in self?.row = nil }
        self.leaving = leaving
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: leaving)
    }
}

private struct RowGroupKey: EnvironmentKey {
    static let defaultValue: (row: PointedRow, namespace: Namespace.ID)? = nil
}

private extension EnvironmentValues {
    var rowGroup: (row: PointedRow, namespace: Namespace.ID)? {
        get { self[RowGroupKey.self] }
        set { self[RowGroupKey.self] = newValue }
    }
}

private struct RowGroup: ViewModifier {
    @State private var pointed = PointedRow()
    @Namespace private var namespace

    func body(content: Content) -> some View {
        content.environment(\.rowGroup, (pointed, namespace))
    }
}

private struct RowHighlight: ViewModifier {
    let color: Color
    @Environment(\.rowGroup) private var group
    @State private var id = UUID()

    func body(content: Content) -> some View {
        if let group {
            content
                .background(Background(pointed: group.row, id: id, namespace: group.namespace, color: color))
                .onHover { $0 ? group.row.enter(id) : group.row.leave(id) }
        } else {
            content
        }
    }

    private struct Background: View {
        @ObservedObject var pointed: PointedRow
        let id: UUID
        let namespace: Namespace.ID
        let color: Color
        @Environment(\.accessibilityReduceMotion) private var reducesMotion

        var body: some View {
            ZStack {
                if pointed.row == id {
                    RowLook(color: color)
                        // One picture for all rows, which moves. Without motion, each row has its own.
                        .matchedGeometryEffect(id: reducesMotion ? id : nil, in: namespace)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(response: 0.26, dampingFraction: 0.82), value: pointed.row)
            // On its way, it would belong to two rows at once for the pointer.
            .allowsHitTesting(false)
        }
    }
}

/// How a row looks while somebody points at it.
struct RowLook: View {
    var color = Color.accentColor
    var strength = 0.1

    var body: some View {
        RoundedRectangle(cornerRadius: SettingsStyle.boxRadius - 3, style: .continuous)
            .inset(by: 3)
            .fill(color.opacity(strength))
    }
}

extension View {
    /// Belongs around rows with `rowHighlight`.
    func rowGroup() -> some View {
        modifier(RowGroup())
    }

    /// Marks the row under the pointer.
    func rowHighlight(_ color: Color = .accentColor) -> some View {
        modifier(RowHighlight(color: color))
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
                .pointerLight(shape, color: isMain ? .white : .controlAccentColor)
                .opacity(isEnabled ? 1 : 0.4)
                .modifier(GivingWay(isPressed: configuration.isPressed))
                .onHover { isPointedAt = $0 }
                .animation(.easeOut(duration: 0.14), value: isPointedAt)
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
                .animation(.easeOut(duration: 0.14), value: isPointedAt)
                .padding(-4)
        }
    }
}

/// For buttons that draw themselves.
struct GivingWayButtonStyle: ButtonStyle {
    /// By how many degrees it turns to face the pointer.
    var turn = 0.0
    /// Whether it gets smaller while it is pressed. That would look strange for a whole row.
    var sinks = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(GivingWay(isPressed: sinks && configuration.isPressed, turn: turn))
    }
}

/// Leans toward the pointer, and sinks a little while it is pressed.
struct GivingWay: ViewModifier {
    let isPressed: Bool
    var turn = 0.0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reducesMotion ? 0.95 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.55), value: isPressed)
            .leaning(2, 1.5, turn: turn)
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
