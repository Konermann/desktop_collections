import SwiftUI

/// Draws again for each picture of the display while something moves. The views of a closed window stay, and no pointer
/// leaves them anymore, so it stops as soon as nobody can see the window.
struct MovingTimeline<Content: View>: View {
    let isMoving: Bool
    var picturesPerSecond = 120.0
    @ViewBuilder let content: (Date) -> Content
    @State private var isSeen = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / picturesPerSecond, paused: !isMoving || !isSeen)) { timeline in
            content(timeline.date)
        }
        .background(WindowSight(isSeen: $isSeen))
    }
}

/// Knows whether somebody can see the window.
private struct WindowSight: NSViewRepresentable {
    @Binding var isSeen: Bool

    func makeNSView(context: Context) -> SightView {
        SightView { isSeen = $0 }
    }

    func updateNSView(_ view: SightView, context: Context) {}

    final class SightView: NSView {
        private let report: (Bool) -> Void

        init(report: @escaping (Bool) -> Void) {
            self.report = report
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            for name in [
                NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification, NSWindow.didBecomeKeyNotification
            ] where window != nil {
                NotificationCenter.default.addObserver(self, selector: #selector(windowDidChange), name: name, object: window)
            }
        }

        @objc private func windowDidChange() {
            // A window that closes is still visible in this moment.
            DispatchQueue.main.async { [weak self] in
                if let window = self?.window {
                    self?.report(window.isVisible && window.occlusionState.contains(.visible))
                }
            }
        }
    }
}
