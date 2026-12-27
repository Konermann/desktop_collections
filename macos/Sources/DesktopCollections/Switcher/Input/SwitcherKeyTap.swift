import AppKit

/// Takes the keys for the switcher while another app has the focus. Everybody else goes without them, so this is
/// only in use while it has to be.
final class SwitcherKeyTap {
    private static let eventMask = CGEventMask(1) << CGEventType.keyDown.rawValue |
        CGEventMask(1) << CGEventType.flagsChanged.rawValue

    private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        return Unmanaged<SwitcherKeyTap>.fromOpaque(userInfo).takeUnretainedValue().handle(type: type, event: event)
    }

    private let handleKey: (NSEvent) -> Bool
    private let handleFlags: (NSEvent) -> Void
    private var port: CFMachPort?

    init(handleKey: @escaping (NSEvent) -> Bool, handleFlags: @escaping (NSEvent) -> Void) {
        self.handleKey = handleKey
        self.handleFlags = handleFlags
    }

    deinit {
        remove()
    }

    /// Needs Accessibility access, as switching desktops does.
    func install() {
        guard port == nil,
              // At the end, so that the shortcuts of the collections still come first.
              let port = CGEvent.tapCreate(
                  tap: .cgSessionEventTap,
                  place: .tailAppendEventTap,
                  options: .defaultTap,
                  eventsOfInterest: Self.eventMask,
                  callback: Self.callback,
                  userInfo: Unmanaged.passUnretained(self).toOpaque()
              ) else {
            return
        }
        self.port = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
    }

    func remove() {
        guard let port else {
            return
        }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        self.port = nil
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let passed = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return passed
        }
        // The keys that switch the desktops have to reach macOS.
        guard event.getIntegerValueField(.eventSourceUserData) != SpaceSwitcher.syntheticDesktopShortcutEventMarker,
              let key = NSEvent(cgEvent: event) else {
            return passed
        }
        if type == .flagsChanged {
            handleFlags(key)
            return passed
        }
        return handleKey(key) ? nil : passed
    }
}
