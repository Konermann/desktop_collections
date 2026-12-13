import ApplicationServices
import CoreGraphics
import Foundation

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

    private let collectionCount: () -> Int
    private let dispatch: (Int) -> Void
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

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
        self.runLoopSource = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: eventTap, enable: true)
        return true
    }

    func remove() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
            self.eventTap = nil
        }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let action = DirectCollectionShortcutPolicy.action(
            keyCode: keyCode,
            collectionCount: collectionCount(),
            hasRequiredModifiers:
                event.flags.intersection(Self.relevantModifiers) == Self.requiredModifiers,
            isSyntheticDesktopSwitch:
                event.getIntegerValueField(.eventSourceUserData) ==
                SpaceSwitcher.syntheticDesktopShortcutEventMarker,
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
}
