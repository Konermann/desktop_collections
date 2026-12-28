import AppKit
import Foundation

/// Listens for everything that the user does while the switcher is open.
final class SwitcherInputController {
    /// From the key for another desktop until macOS shows it, on a busy Mac.
    private static let longestDesktopChange: TimeInterval = 2
    /// After a change, macOS gives the focus to the app that was used last on the new desktop.
    private static let timeToSettle: TimeInterval = 0.8

    private var monitors: [Any] = []
    private var observers: [(center: NotificationCenter, observer: NSObjectProtocol)] = []
    private var takeFocus: (() -> Void)?
    private var keyTap: SwitcherKeyTap?
    private var desktopsChangeUntil: TimeInterval = 0
    private var isWaitingForDesktops = false
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Off in the tests, which must not take the keys of the person at this Mac.
    var takesKeysOfOtherApps = true

    deinit {
        removeMonitors()
    }

    func install(
        handleKey: @escaping (NSEvent) -> Bool,
        handleFlags: @escaping (NSEvent) -> Void,
        recordMouseMovement: @escaping (NSEvent) -> Void,
        takeFocus: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) {
        removeMonitors()
        self.takeFocus = takeFocus
        keyTap = SwitcherKeyTap(handleKey: handleKey, handleFlags: handleFlags)

        monitors = [
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                handleKey(event) ? nil : event
            },
            NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
                handleFlags(event)
                return nil
            },
            NSEvent.addLocalMonitorForEvents(
                matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
            ) { event in
                recordMouseMovement(event)
                return event
            },
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { _ in
                DispatchQueue.main.async(execute: cancel)
            }
        ].compactMap { $0 }

        observe(NSApplication.didResignActiveNotification, of: .default) { [weak self] in
            guard let self, isDesktopChanging else {
                cancel()
                return
            }
            takeFocus()
        }
        observe(NSWorkspace.activeSpaceDidChangeNotification, of: NSWorkspace.shared.notificationCenter) { [weak self] in
            guard let self, isDesktopChanging else {
                return
            }
            desktopsChangeUntil = now() + Self.timeToSettle
            takeFocus()
        }
    }

    /// Keeps the switcher open although the desktops behind it change. It takes back the focus as soon as it loses
    /// it. That can take a third of a second, in which nobody should type into another app by accident.
    func desktopsWillChange() {
        guard takeFocus != nil else {
            return
        }
        desktopsChangeUntil = now() + Self.longestDesktopChange
        if takesKeysOfOtherApps {
            keyTap?.install()
        }
        if !isWaitingForDesktops {
            isWaitingForDesktops = true
            waitForDesktops()
        }
    }

    private var isDesktopChanging: Bool {
        now() < desktopsChangeUntil
    }

    private func waitForDesktops() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else {
                return
            }
            guard isDesktopChanging else {
                isWaitingForDesktops = false
                // Without the focus, the switcher still needs the keys.
                if NSApp.isActive {
                    keyTap?.remove()
                }
                return
            }
            if !NSApp.isActive {
                takeFocus?()
            }
            waitForDesktops()
        }
    }

    private func observe(_ name: Notification.Name, of center: NotificationCenter, _ action: @escaping () -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in action() }))
    }

    func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        observers.forEach { $0.center.removeObserver($0.observer) }
        observers = []
        keyTap?.remove()
        keyTap = nil
        takeFocus = nil
        desktopsChangeUntil = 0
    }
}
