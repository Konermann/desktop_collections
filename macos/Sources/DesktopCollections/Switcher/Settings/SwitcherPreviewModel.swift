import Combine
import Foundation

/// What the preview shows: the current settings, one of the bubbles, or the option under the pointer or with the
/// keyboard focus. The rest of the page does not watch this, so nothing else has to be drawn when the pointer moves.
final class SwitcherPreviewModel: ObservableObject {
    let renderer: SwitcherPreviewRenderer
    @Published private(set) var variant: SwitcherPreviewRenderer.Variant?
    /// Grows with every change, so that the preview knows when to draw again.
    @Published private(set) var revision = 0
    /// What the page "Collections" says about the thing under the pointer.
    @Published private var explanation: String?
    private var pendingLeave: DispatchWorkItem?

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

    /// On the way from one option to the next, the preview does not go back in between.
    func point(at variant: SwitcherPreviewRenderer.Variant, isPointedAt: Bool) {
        if isPointedAt {
            pendingLeave?.cancel()
            self.variant = variant
        } else if self.variant == variant {
            let leave = DispatchWorkItem { [weak self] in
                self?.variant = nil
            }
            pendingLeave = leave
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: leave)
        }
    }

    /// Shows the result of a click, even if the pointer is still there.
    func showSettings() {
        pendingLeave?.cancel()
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
