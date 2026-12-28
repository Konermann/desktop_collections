import Combine
import SwiftUI

/// Whether somebody scrolls right now. What is below the pointer then changes so fast that nothing should react to it.
final class Scrolling {
    static let shared = Scrolling()
    /// How long a page rests between two parts of the same movement.
    private static let pause = 0.12

    let changes = CurrentValueSubject<Bool, Never>(false)
    private var end: DispatchWorkItem?
    private weak var view: NSView?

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

    @objc private func goOn(_ notification: Notification) {
        end?.cancel()
        let end = DispatchWorkItem { [weak self] in self?.stop() }
        self.end = end
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause, execute: end)
        if !isActive {
            view = notification.object as? NSView
            changes.send(true)
        }
    }

    @objc private func stop() {
        end?.cancel()
        if isActive {
            changes.send(false)
            // Something else is under the pointer now, maybe a text field.
            view.map { $0.window?.invalidateCursorRects(for: $0) }
        }
    }
}

/// Shows something that can scroll.
///
/// After each step, macOS asks what is under the pointer how the pointer should look, and then sets it, even if it stays the
/// same. If it has its own colors in the system settings, macOS draws it again each time, which takes a third of a picture.
final class ScrollingHostingView<Content: View>: NSHostingView<Content> {
    override func cursorUpdate(with event: NSEvent) {
        if !Scrolling.shared.isActive {
            super.cursorUpdate(with: event)
        }
    }
}

// MARK: - Pointer

/// Where the pointer is on a view. While somebody scrolls, it counts as nowhere.
final class RestingPointer<Place: Equatable> {
    private let nowhere: Place
    /// Where it is, and where the view thinks that it is.
    private var place: Place, told: Place
    private var scrolling: AnyCancellable?
    /// The one from the newest picture, because an older one can know an older state of the page.
    var tell: (Place) -> Void = { _ in }

    init(nowhere: Place) {
        self.nowhere = nowhere
        (place, told) = (nowhere, nowhere)
    }

    func move(to place: Place) {
        self.place = place
        if place == nowhere {
            scrolling = nil
        } else if scrolling == nil {
            // Only the few views under the pointer have to know when somebody scrolls.
            scrolling = Scrolling.shared.changes.dropFirst().sink { [weak self] _ in self?.update() }
        }
        update()
    }

    private func update() {
        let new = Scrolling.shared.isActive ? nowhere : place
        if new != told {
            told = new
            tell(new)
        }
    }
}

private struct HoverAtRest: ViewModifier {
    let action: (Bool) -> Void
    @State private var pointer = RestingPointer(nowhere: false)

    func body(content: Content) -> some View {
        pointer.tell = action
        return content.onHover { pointer.move(to: $0) }
    }
}

private struct ContinuousHoverAtRest: ViewModifier {
    let action: (CGPoint?) -> Void
    @State private var pointer = RestingPointer<CGPoint?>(nowhere: nil)

    func body(content: Content) -> some View {
        pointer.tell = action
        return content.onContinuousHover { phase in
            if case .active(let place) = phase {
                pointer.move(to: place)
            } else {
                pointer.move(to: nil)
            }
        }
    }
}

extension View {
    /// Like `onHover`, but only while nobody scrolls.
    func onHoverAtRest(_ action: @escaping (Bool) -> Void) -> some View {
        modifier(HoverAtRest(action: action))
    }

    /// Like `onContinuousHover`, but only while nobody scrolls. The place is `nil` if the pointer is somewhere else.
    func onContinuousHoverAtRest(_ action: @escaping (CGPoint?) -> Void) -> some View {
        modifier(ContinuousHoverAtRest(action: action))
    }
}
