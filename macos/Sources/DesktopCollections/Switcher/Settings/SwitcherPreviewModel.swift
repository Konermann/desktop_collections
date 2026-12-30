import AppKit
import Combine

/// What the preview shows: the current settings, one of the bubbles, or the option under the pointer or with the
/// keyboard focus. The rest of the page does not watch this, so nothing else has to be drawn when the pointer moves.
final class SwitcherPreviewModel: ObservableObject {
    let renderer: SwitcherPreviewRenderer
    @Published private(set) var variant: SwitcherPreviewRenderer.Variant?
    /// Grows with every change, so that the preview knows when to draw again.
    @Published private(set) var revision = 0
    /// What the page "Collections" says about the thing under the pointer.
    @Published private var explanation: String?
    /// What the pointer is on, which the preview shows as soon as the pointer rests there.
    private var pointed: SwitcherPreviewRenderer.Variant?
    private var pendingChange: DispatchWorkItem?
    private var lastChange: TimeInterval = 0
    /// How long the pointer has to rest, and what counts as rest, in points.
    private static let rest = 0.08, stillness = 10.0
    /// Where the pointer is, what time it is, and how to do something later. Tests decide this themselves.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var later: (TimeInterval, DispatchWorkItem) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1) }

    init(app: AppCoordinator) {
        renderer = SwitcherPreviewRenderer(app: app)
    }

    /// The bubble whose apps it shows. Without one, it is as the switcher would open now.
    var focus: BubbleID? {
        get { renderer.focus }
        set {
            if newValue != renderer.focus {
                renderer.focus = newValue
                drawAgain()
            }
        }
    }

    /// Nothing while nobody points at something.
    var help: String? {
        switch variant {
        case .option(let option, let isOn): option.help(isOn: isOn)
        case .quickAccess(let mode): mode.help
        case nil: explanation
        }
    }

    func explain(_ text: String?) {
        if text != explanation {
            explanation = text
        }
    }

    /// Options that the pointer only passes change nothing, and every change is complete before the next one.
    func point(at variant: SwitcherPreviewRenderer.Variant, isPointedAt: Bool) {
        guard isPointedAt || pointed == variant else {
            return
        }
        pointed = isPointedAt ? variant : nil
        let fades = lastChange + Motion[.highlight].time - now()
        showPointed(after: max(fades, Self.rest))
    }

    /// Waits on if the pointer has moved until then.
    private func showPointed(after seconds: TimeInterval) {
        pendingChange?.cancel()
        let last = pointer()
        let change = DispatchWorkItem { [weak self] in
            guard let self, self.variant != self.pointed else {
                return
            }
            let place = self.pointer()
            guard hypot(place.x - last.x, place.y - last.y) < Self.stillness else {
                return self.showPointed(after: Self.rest)
            }
            self.variant = self.pointed
            self.lastChange = self.now()
        }
        pendingChange = change
        later(seconds, change)
    }

    /// Shows the result of a click, even if the pointer is still there.
    func showSettings() {
        pendingChange?.cancel()
        pointed = nil
        variant = nil
    }

    /// For another page. What goes away under the pointer does not always say so.
    func forgetPointer() {
        showSettings()
        explain(nil)
    }

    func drawAgain() {
        revision += 1
    }
}
