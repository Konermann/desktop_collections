import AppKit
import Carbon

/// Gets the focus for the switcher, even out of a password field.
///
/// While a password field has the focus, macOS refuses it to every app that asks, unless this app keeps its own keys
/// secret as well. The switcher does so until it has the focus. It may, because it only opens after a key press.
final class SwitcherFocus {
    /// With secure input, no app but the one with the focus gets any keys.
    struct SecureInput {
        var isOn: () -> Bool
        var turnOn: () -> Void
        var turnOff: () -> Void

        static let macOS = SecureInput(
            isOn: { IsSecureEventInputEnabled() },
            turnOn: { EnableSecureEventInput() },
            turnOff: { DisableSecureEventInput() }
        )
    }

    private let secureInput: SecureInput
    private let isActive: () -> Bool
    private let activate: () -> Void
    private var observer: NSObjectProtocol?

    init(
        secureInput: SecureInput = .macOS,
        isActive: @escaping () -> Bool = { NSApp.isActive },
        activate: @escaping () -> Void = { NSApp.activate(ignoringOtherApps: true) }
    ) {
        self.secureInput = secureInput
        self.isActive = isActive
        self.activate = activate
    }

    deinit {
        stopTaking()
    }

    func take() {
        if observer == nil, !isActive(), secureInput.isOn() {
            secureInput.turnOn()
            observer = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.stopTaking()
            }
        }
        activate()
    }

    /// Also when the switcher closes without ever having had the focus. macOS counts, so each start needs one end.
    func stopTaking() {
        guard let observer else {
            return
        }
        NotificationCenter.default.removeObserver(observer)
        self.observer = nil
        secureInput.turnOff()
    }
}
