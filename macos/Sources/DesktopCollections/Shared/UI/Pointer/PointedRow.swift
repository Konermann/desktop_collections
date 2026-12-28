import Combine
import SwiftUI

/// Whether somebody scrolls right now. What is below the pointer then changes so fast that nothing should react to it.
final class Scrolling {
    static let shared = Scrolling()
    /// How long a page rests between two parts of the same movement.
    private static let pause = 0.12

    let changes = CurrentValueSubject<Bool, Never>(false)
    private var end: DispatchWorkItem?

    private init() {
        // The wheel of a mouse only sends these.
        NotificationCenter.default.addObserver(
            self, selector: #selector(goOn), name: NSScrollView.didLiveScrollNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(stop), name: NSScrollView.didEndLiveScrollNotification, object: nil
        )
    }

    var isActive: Bool {
        changes.value
    }

    @objc private func goOn() {
        end?.cancel()
        let end = DispatchWorkItem { [weak self] in self?.stop() }
        self.end = end
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause, execute: end)
        if !isActive {
            changes.send(true)
        }
    }

    @objc private func stop() {
        end?.cancel()
        if isActive {
            changes.send(false)
        }
    }
}

/// The row of a box under the pointer. One highlight slides from row to row.
final class PointedRow: ObservableObject {
    struct Row: Equatable {
        let id: UUID
        /// In the box.
        var frame: CGRect
        let color: Color
    }

    /// The highlight stays at its last row while it fades.
    struct Highlight: Equatable {
        var frame = CGRect.zero
        var color = Color.accentColor
        var isVisible = false
        /// One that was gone starts at its new row and does not come from somewhere else.
        var slides = false
    }

    let space = UUID()
    @Published private(set) var highlight = Highlight()
    private(set) var row: Row?
    private var leaving: DispatchWorkItem?
    private var scrolling: AnyCancellable?

    init() {
        scrolling = Scrolling.shared.changes.dropFirst().sink { [weak self] isScrolling in
            isScrolling ? self?.fade() : self?.show()
        }
    }

    func enter(_ row: Row) {
        leaving?.cancel()
        self.row = row
        if !Scrolling.shared.isActive {
            show()
        }
    }

    /// There is a line between two rows. The highlight waits for the next one instead of starting anew.
    func leave(_ id: UUID) {
        guard row?.id == id else {
            return
        }
        leaving?.cancel()
        let leaving = DispatchWorkItem { [weak self] in
            self?.row = nil
            self?.fade()
        }
        self.leaving = leaving
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: leaving)
    }

    /// The box has changed, and the row with it.
    func move(_ id: UUID, to frame: CGRect) {
        if row?.id == id, row?.frame != frame {
            row?.frame = frame
            show()
        }
    }

    private func show() {
        guard let row else {
            return
        }
        let new = Highlight(frame: row.frame, color: row.color, isVisible: true, slides: highlight.isVisible)
        if new != highlight {
            highlight = new
        }
    }

    private func fade() {
        if highlight.isVisible {
            highlight.isVisible = false
        }
    }
}

private struct RowGroupKey: EnvironmentKey {
    static let defaultValue: PointedRow? = nil
}

private extension EnvironmentValues {
    var rowGroup: PointedRow? {
        get { self[RowGroupKey.self] }
        set { self[RowGroupKey.self] = newValue }
    }
}

private struct RowGroup: ViewModifier {
    @StateObject private var pointed = PointedRow()

    func body(content: Content) -> some View {
        content
            .environment(\.rowGroup, pointed)
            .background(alignment: .topLeading) { HighlightView(pointed: pointed) }
            .coordinateSpace(name: pointed.space)
    }

    private struct HighlightView: View {
        @ObservedObject var pointed: PointedRow
        @Environment(\.accessibilityReduceMotion) private var reducesMotion

        var body: some View {
            let highlight = pointed.highlight
            RowLook(color: highlight.color)
                .frame(width: highlight.frame.width, height: highlight.frame.height)
                .offset(x: highlight.frame.minX, y: highlight.frame.minY)
                .animation(highlight.slides && !reducesMotion ? Motion.follow(.highlight) : nil, value: highlight.frame)
                .opacity(highlight.isVisible ? 1 : 0)
                .animation(Motion.follow(.highlight), value: highlight.isVisible)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct RowHighlight: ViewModifier {
    /// Changes without a new picture of the row.
    private final class Place {
        let id = UUID()
        var frame = CGRect.zero
    }

    let color: Color
    @Environment(\.rowGroup) private var group
    @State private var place = Place()

    func body(content: Content) -> some View {
        if let group {
            content
                .background(GeometryReader { area in
                    let frame = area.frame(in: .named(group.space))
                    Color.clear
                        .onAppear { place.frame = frame }
                        .onChange(of: frame) { frame in
                            place.frame = frame
                            group.move(place.id, to: frame)
                        }
                })
                .onHover { isInside in
                    if isInside {
                        group.enter(PointedRow.Row(id: place.id, frame: place.frame, color: color))
                    } else {
                        group.leave(place.id)
                    }
                }
        } else {
            content
        }
    }
}

/// How a row looks while somebody points at it.
struct RowLook: View {
    var color = Color.accentColor
    var strength = 0.09

    var body: some View {
        RoundedRectangle(cornerRadius: SettingsStyle.boxRadius - 3, style: .continuous)
            .inset(by: 3)
            .fill(color.opacity(min(strength * Motion[.highlight].strength, 1)))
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
