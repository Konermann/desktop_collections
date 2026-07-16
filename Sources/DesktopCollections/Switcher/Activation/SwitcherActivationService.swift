import AppKit
import Carbon
import CoreGraphics
import Foundation

final class SwitcherActivationService {
    enum WindowVisibilityStatus: Equatable {
        case visible
        case noVisibleWindow
        case unknown

        var isVisibleOrUnknown: Bool {
            self != .noVisibleWindow
        }
    }

    private let currentProcessID: pid_t

    init(currentProcessID: pid_t = ProcessInfo.processInfo.processIdentifier) {
        self.currentProcessID = currentProcessID
    }

    func capturePreviousApplication() -> NSRunningApplication? {
        let currentApplication = NSWorkspace.shared.frontmostApplication
        guard currentApplication?.processIdentifier != currentProcessID else {
            return nil
        }
        return currentApplication
    }

    func captureAppOrderSnapshot() -> [NSRunningApplication] {
        var applicationsByPID: [pid_t: NSRunningApplication] = [:]
        for application in NSWorkspace.shared.runningApplications {
            guard application.activationPolicy == .regular,
                  !application.isTerminated,
                  application.processIdentifier != currentProcessID else {
                continue
            }
            applicationsByPID[application.processIdentifier] = application
        }

        return visibleApplicationProcessIDsInFrontToBackOrder()
            .compactMap { applicationsByPID[$0] }
    }

    func restoreAppOrderSnapshot(_ applications: [NSRunningApplication]) {
        guard !applications.isEmpty else {
            return
        }

        for application in applications.reversed() where !application.isTerminated {
            application.activate(options: [])
        }
    }

    func visibleApplicationProcessIDsInFrontToBackOrder() -> [pid_t] {
        (visibleWindowInfo() ?? []).compactMap { window in
            guard Self.normalWindowDetails(from: window) != nil else {
                return nil
            }
            return Self.processIDValue(window[kCGWindowOwnerPID as String])
        }
        .deduplicated()
    }

    func visibleApplicationProcessIDs() -> Set<pid_t> {
        (visibleWindowInfo() ?? []).reduce(into: Set<pid_t>()) { result, window in
            guard let details = Self.normalWindowDetails(from: window) else {
                return
            }
            result.insert(details.processID)
        }
    }

    func applicationHasVisibleNormalWindow(_ application: NSRunningApplication) -> Bool {
        Self.visibleNormalWindowStatus(
            processID: application.processIdentifier,
            windowInfo: visibleWindowInfo()
        ).isVisibleOrUnknown
    }

    func visibleNormalWindowIDs(_ application: NSRunningApplication) -> Set<WindowID>? {
        guard let windowInfo = visibleWindowInfo() else {
            return nil
        }
        return Set(windowInfo.compactMap { window in
            guard let details = Self.normalWindowDetails(from: window),
                  details.processID == application.processIdentifier,
                  let windowID = Self.windowIDValue(window[kCGWindowNumber as String]) else {
                return nil
            }
            return windowID
        })
    }

    func reopenApplication(_ application: NSRunningApplication) -> Bool {
        guard !application.isTerminated,
              application.isFinishedLaunching else {
            return false
        }

        let targetDescriptor = NSAppleEventDescriptor(processIdentifier: application.processIdentifier)
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass),
            eventID: AEEventID(kAEReopenApplication),
            targetDescriptor: targetDescriptor,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )

        do {
            _ = try event.sendEvent(options: [.noReply], timeout: 1)
            return true
        } catch {
            return false
        }
    }

    func openWebURLs(_ urls: [URL], in application: NSRunningApplication) -> Bool {
        guard !urls.isEmpty,
              !application.isTerminated,
              application.isFinishedLaunching else {
            return false
        }

        let targetDescriptor = NSAppleEventDescriptor(processIdentifier: application.processIdentifier)
        for url in urls {
            let event = NSAppleEventDescriptor(
                eventClass: AEEventClass(kInternetEventClass),
                eventID: AEEventID(kAEGetURL),
                targetDescriptor: targetDescriptor,
                returnID: AEReturnID(kAutoGenerateReturnID),
                transactionID: AETransactionID(kAnyTransactionID)
            )
            event.setParam(
                NSAppleEventDescriptor(string: url.absoluteString),
                forKeyword: AEKeyword(keyDirectObject)
            )

            do {
                _ = try event.sendEvent(options: [.noReply], timeout: 1)
            } catch {
                return false
            }
        }
        return true
    }

    private func visibleWindowInfo() -> [[String: Any]]? {
        CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]]
    }

    static func visibleNormalWindowStatus(
        processID: pid_t,
        windowInfo: [[String: Any]]?
    ) -> WindowVisibilityStatus {
        guard let windowInfo else {
            return .unknown
        }

        return windowInfo.contains { window in
            guard let details = normalWindowDetails(from: window) else {
                return false
            }
            return details.processID == processID
        } ? .visible : .noVisibleWindow
    }

    private static func normalWindowDetails(from window: [String: Any]) -> (processID: pid_t, width: CGFloat, height: CGFloat)? {
        guard let layer = Self.intValue(window[kCGWindowLayer as String]),
              layer == 0,
              let ownerPID = Self.processIDValue(window[kCGWindowOwnerPID as String]),
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let width = Self.cgFloatValue(bounds["Width"]),
              let height = Self.cgFloatValue(bounds["Height"]),
              width > 32,
              height > 32 else {
            return nil
        }
        return (ownerPID, width, height)
    }

    static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        return value as? Int
    }

    static func processIDValue(_ value: Any?) -> pid_t? {
        if let number = value as? NSNumber {
            return pid_t(number.int32Value)
        }
        if let int = value as? Int {
            return pid_t(int)
        }
        return nil
    }

    static func windowIDValue(_ value: Any?) -> WindowID? {
        if let number = value as? NSNumber {
            return number.uint32Value
        }
        if let int = value as? Int,
           int >= 0,
           int <= Int(UInt32.max) {
            return WindowID(int)
        }
        return value as? WindowID
    }

    static func cgFloatValue(_ value: Any?) -> CGFloat? {
        if let number = value as? NSNumber {
            return CGFloat(truncating: number)
        }
        if let double = value as? Double {
            return CGFloat(double)
        }
        if let int = value as? Int {
            return CGFloat(int)
        }
        return nil
    }
}

private extension Array where Element == pid_t {
    func deduplicated() -> [pid_t] {
        var seen = Set<pid_t>()
        return filter { seen.insert($0).inserted }
    }
}
