import ApplicationServices
import CoreGraphics
import Foundation

/// Watches for Control+Option+digit. macOS sends every key press through here before any app sees it,
/// so this runs on its own thread: a busy main thread must never delay typing in other apps.
final class DirectCollectionHotKeyMonitor {
    private static let relevantModifiers: CGEventFlags = [
        .maskControl,
        .maskAlternate,
        .maskShift,
        .maskCommand
    ]
    private static let requiredModifiers: CGEventFlags = [.maskControl, .maskAlternate]
    private static let eventMask = (CGEventMask(1) << CGEventType.keyDown.rawValue) |
        (CGEventMask(1) << CGEventType.keyUp.rawValue)

    private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let monitor = Unmanaged<DirectCollectionHotKeyMonitor>
            .fromOpaque(userInfo)
            .takeUnretainedValue()
        return monitor.handle(type: type, event: event)
    }

    /// Both run on the main thread.
    private let collectionCount: () -> Int
    private let dispatch: (Int) -> Void
    private var eventTap: CFMachPort?
    private var lastCollectionCount = 0

    var isInstalled: Bool {
        eventTap != nil
    }

    init(
        collectionCount: @escaping () -> Int,
        dispatch: @escaping (Int) -> Void
    ) {
        self.collectionCount = collectionCount
        self.dispatch = dispatch
    }

    deinit {
        remove()
    }

    func install() -> Bool {
        if eventTap != nil {
            return true
        }
        guard AXIsProcessTrusted() else {
            return false
        }

        let userInfo = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        guard let eventTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: Self.callback,
            userInfo: userInfo
        ),
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0) else {
            return false
        }

        self.eventTap = eventTap
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
            CGEvent.tapEnable(tap: eventTap, enable: true)
            // Returns once remove() has invalidated the port.
            CFRunLoopRun()
        }
        thread.name = "Collection shortcuts"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func remove() {
        guard let eventTap else {
            return
        }
        CGEvent.tapEnable(tap: eventTap, enable: false)
        CFMachPortInvalidate(eventTap)
        self.eventTap = nil
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            DispatchQueue.main.async { [weak self] in
                if let eventTap = self?.eventTap {
                    CGEvent.tapEnable(tap: eventTap, enable: true)
                }
            }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        guard event.flags.intersection(Self.relevantModifiers) == Self.requiredModifiers,
              event.getIntegerValueField(.eventSourceUserData) !=
                SpaceSwitcher.syntheticDesktopShortcutEventMarker,
              DirectCollectionShortcutPolicy.isDigit(keyCode) else {
            return Unmanaged.passUnretained(event)
        }
        let action = DirectCollectionShortcutPolicy.action(
            keyCode: keyCode,
            collectionCount: currentCollectionCount(),
            isKeyDown: type == .keyDown,
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        )

        switch action {
        case .passThrough:
            return Unmanaged.passUnretained(event)
        case .consume:
            return nil
        case .activate(let collectionIndex):
            DispatchQueue.main.async { [dispatch] in
                dispatch(collectionIndex)
            }
            return nil
        }
    }

    /// Uses the last known number if the main thread is busy, for example with Mission Control.
    private func currentCollectionCount() -> Int {
        final class Answer {
            var count = 0
        }
        let answer = Answer()
        let answered = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { [collectionCount] in
            answer.count = collectionCount()
            answered.signal()
        }
        if answered.wait(timeout: .now() + 0.1) == .success {
            lastCollectionCount = answer.count
        }
        return lastCollectionCount
    }
}
