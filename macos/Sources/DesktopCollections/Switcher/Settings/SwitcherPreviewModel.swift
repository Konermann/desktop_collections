import Combine
import Foundation

/// What the preview shows: the current settings, or the option under the pointer or with the keyboard focus.
/// The rest of the page does not watch this, so nothing else has to be drawn when the pointer moves.
final class SwitcherPreviewModel: ObservableObject {
    let renderer: SwitcherPreviewRenderer
    @Published private(set) var variant: SwitcherPreviewRenderer.Variant?
    /// Grows with every change, so that the preview knows when to draw again.
    @Published private(set) var revision = 0
    private var pendingLeave: DispatchWorkItem?

    init(app: AppCoordinator) {
        renderer = SwitcherPreviewRenderer(app: app)
    }

    var help: String {
        switch variant {
        case .option(let option): option.help
        case .quickAccess(let mode): mode.help
        case nil: "This is how it looks now."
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

    func drawAgain() {
        revision += 1
    }
}
