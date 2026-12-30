import AppKit

/// Calls back before each frame that the display shows, as long as something moves.
final class FrameClock: NSObject {
    /// The display keeps a running clock alive, but the clock does not keep the view.
    private weak var view: NSView?
    private let tick: (_ seconds: Double) -> Void
    private var link: AnyObject?
    private var timer: Timer?
    private var lastTick: CFTimeInterval?
    /// The slow waves of an outline need fewer frames than something that moves.
    var isFast = false {
        didSet {
            if isFast != oldValue {
                setFrameRate()
            }
        }
    }

    init(view: NSView, tick: @escaping (_ seconds: Double) -> Void) {
        self.view = view
        self.tick = tick
    }

    deinit {
        stop()
    }

    var isRunning: Bool {
        link != nil || timer != nil
    }

    func start() {
        guard !isRunning, let view, view.window != nil else {
            return
        }
        lastTick = nil
        if #available(macOS 14, *) {
            let link = view.displayLink(target: self, selector: #selector(nextFrame))
            self.link = link
            setFrameRate()
            // Common modes keep it going while a menu is open or the window changes its size.
            link.add(to: .main, forMode: .common)
        } else {
            let timer = Timer(timeInterval: 1 / 60, target: self, selector: #selector(nextFrame), userInfo: nil, repeats: true)
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func stop() {
        if #available(macOS 14, *) {
            (link as? CADisplayLink)?.invalidate()
        }
        link = nil
        timer?.invalidate()
        timer = nil
    }

    private func setFrameRate() {
        if #available(macOS 14, *) {
            (link as? CADisplayLink)?.preferredFrameRateRange = isFast
                ? CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                : CAFrameRateRange(minimum: 15, maximum: 30, preferred: 20)
        }
    }

    @objc private func nextFrame() {
        guard view?.window != nil else {
            stop()
            return
        }
        let now = CACurrentMediaTime()
        // After a pause, nothing should jump.
        tick(min(lastTick.map { now - $0 } ?? 1 / 60, 0.1))
        lastTick = now
    }
}
