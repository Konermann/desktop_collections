import Carbon
import Foundation

struct HotKeyShortcutSet {
    var previous: KeyboardShortcut?
    var next: KeyboardShortcut?
    var show: KeyboardShortcut?
    var restore: KeyboardShortcut?
    var windowSwitcher: KeyboardShortcut?
}

final class HotKeyManager {
    private static let hotKeySignature: OSType = 0x53505354
    private static let callback: EventHandlerUPP = { _, event, userData in
        guard let event,
              let userData else {
            return noErr
        }

        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr else {
            return status
        }

        let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
        manager.handlePressedHotKey(id: hotKeyID.id)
        return noErr
    }

    private let dispatch: (RegisteredHotKey) -> Void
    private var eventHandler: EventHandlerRef?
    private var registeredHotKeys: [RegisteredHotKey: EventHotKeyRef] = [:]

    init(dispatch: @escaping (RegisteredHotKey) -> Void) {
        self.dispatch = dispatch
    }

    deinit {
        remove()
    }

    func install(shortcuts: HotKeyShortcutSet) -> Bool {
        guard installEventHandler() == noErr else {
            return false
        }
        return register(shortcuts: shortcuts)
    }

    func remove() {
        unregister()
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }

    @discardableResult
    func register(shortcuts: HotKeyShortcutSet) -> Bool {
        unregister()

        let shortcutsByHotKey: [(KeyboardShortcut?, RegisteredHotKey)] = [
            (shortcuts.previous, .previousCollection),
            (shortcuts.next, .nextCollection),
            (shortcuts.show, .showWindow),
            (shortcuts.restore, .restoreCollection),
            (shortcuts.windowSwitcher, .windowSwitcher)
        ]
        let statuses = shortcutsByHotKey.compactMap { shortcut, hotKey in
            shortcut.map { register($0, for: hotKey) }
        }
        return statuses.allSatisfy { $0 == noErr }
    }

    func unregister() {
        for hotKeyRef in registeredHotKeys.values {
            UnregisterEventHotKey(hotKeyRef)
        }
        registeredHotKeys.removeAll()
    }

    private func installEventHandler() -> OSStatus {
        guard eventHandler == nil else {
            return noErr
        }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        return InstallEventHandler(
            GetApplicationEventTarget(),
            Self.callback,
            1,
            &eventSpec,
            userData,
            &eventHandler
        )
    }

    private func register(_ shortcut: KeyboardShortcut, for hotKey: RegisteredHotKey) -> OSStatus {
        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: hotKey.rawValue)
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode),
            shortcut.carbonModifierFlags,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let hotKeyRef {
            registeredHotKeys[hotKey] = hotKeyRef
        }
        return status
    }

    private func handlePressedHotKey(id: UInt32) {
        guard let hotKey = RegisteredHotKey(rawValue: id) else {
            return
        }

        DispatchQueue.main.async { [dispatch] in
            dispatch(hotKey)
        }
    }
}
