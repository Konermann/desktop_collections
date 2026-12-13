import AppKit
import Foundation

final class SwitcherInputController {
    var keyMonitor: Any?
    var flagsMonitor: Any?
    var mouseMonitor: Any?
    var globalMouseDownMonitor: Any?
    var resignActiveObserver: NSObjectProtocol?

    deinit {
        removeMonitors()
    }

    func install(
        handleKey: @escaping (NSEvent) -> Bool,
        handleFlags: @escaping (NSEvent) -> Void,
        recordMouseMovement: @escaping (NSEvent) -> Void,
        cancelFromOutsideClick: @escaping () -> Void,
        shouldIgnoreResignActive: @escaping () -> Bool,
        cancelFromResignActive: @escaping () -> Void
    ) {
        removeMonitors()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handleKey(event) ? nil : event
        }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            handleFlags(event)
            return nil
        }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        ) { event in
            recordMouseMovement(event)
            return event
        }
        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { _ in
            DispatchQueue.main.async(execute: cancelFromOutsideClick)
        }
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApp,
            queue: .main
        ) { _ in
            guard !shouldIgnoreResignActive() else {
                return
            }
            cancelFromResignActive()
        }
    }

    func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
            self.flagsMonitor = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let globalMouseDownMonitor {
            NSEvent.removeMonitor(globalMouseDownMonitor)
            self.globalMouseDownMonitor = nil
        }
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
            self.resignActiveObserver = nil
        }
    }
}
