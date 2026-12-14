import ApplicationServices
import CoreGraphics
import Darwin
import Foundation

final class ApplicationWindowFocusService {
    struct OpenNormalWindows {
        var ids: Set<WindowID>
        var hasAny: Bool
    }

    struct FocusToken {
        fileprivate let applicationElement: AXUIElement
        fileprivate let windowElement: AXUIElement?
        let windowID: WindowID?
        let displayID: String?
    }

    private typealias AXUIElementGetWindowFunction = @convention(c) (
        AXUIElement,
        UnsafeMutablePointer<CGWindowID>
    ) -> AXError

    private let getWindowID: AXUIElementGetWindowFunction?

    init() {
        let processHandle = UnsafeMutableRawPointer(bitPattern: -2)
        getWindowID = dlsym(processHandle, "_AXUIElementGetWindow").map {
            unsafeBitCast($0, to: AXUIElementGetWindowFunction.self)
        }
    }

    func capture(processID: pid_t, displays: [DisplayInfo]) -> FocusToken {
        let applicationElement = AXUIElementCreateApplication(processID)
        let windowElement = focusedWindow(of: applicationElement)
        return FocusToken(
            applicationElement: applicationElement,
            windowElement: windowElement,
            windowID: windowElement.flatMap { windowID(for: $0) },
            displayID: windowElement.flatMap { displayID(for: $0, displays: displays) }
        )
    }

    @discardableResult
    func focusApplication(processID: pid_t) -> Bool {
        let applicationElement = AXUIElementCreateApplication(processID)
        let windowElement = focusedWindow(of: applicationElement) ??
            mainWindow(of: applicationElement) ??
            firstNormalWindow(of: applicationElement)
        return focus(applicationElement: applicationElement, windowElement: windowElement)
    }

    func focusWindow(processID: pid_t, matching windowIDs: Set<WindowID>) -> Bool {
        guard !windowIDs.isEmpty else {
            return false
        }

        let applicationElement = AXUIElementCreateApplication(processID)
        let matchingWindows = windows(of: applicationElement).filter { element in
            windowID(for: element).map(windowIDs.contains) == true
        }
        guard let window = preferredMatchingWindow(from: matchingWindows) else {
            return false
        }

        return focus(applicationElement: applicationElement, windowElement: window)
    }

    func focusedWindowID(processID: pid_t) -> WindowID? {
        let applicationElement = AXUIElementCreateApplication(processID)
        if let focused = focusedWindow(of: applicationElement),
           let id = windowID(for: focused) {
            return id
        }
        if let main = mainWindow(of: applicationElement),
           let id = windowID(for: main) {
            return id
        }
        return nil
    }

    func isWindowFocused(processID: pid_t, matching windowIDs: Set<WindowID>) -> Bool {
        guard !windowIDs.isEmpty else {
            return false
        }
        let applicationElement = AXUIElementCreateApplication(processID)
        if let focused = focusedWindow(of: applicationElement),
           let id = windowID(for: focused),
           windowIDs.contains(id) {
            return true
        }
        if let main = mainWindow(of: applicationElement),
           let id = windowID(for: main),
           windowIDs.contains(id) {
            return true
        }
        return false
    }

    func openNormalWindows(processID: pid_t) -> OpenNormalWindows? {
        let applicationElement = AXUIElementCreateApplication(processID)
        guard let windows = windowElements(of: applicationElement) else {
            return nil
        }
        var ids: Set<WindowID> = []
        var hasAny = false
        for window in windows {
            guard booleanAttribute(kAXMinimizedAttribute, from: window) != true,
                  stringAttribute(kAXRoleAttribute, from: window) == kAXWindowRole,
                  let size = sizeAttribute(kAXSizeAttribute, from: window) else {
                continue
            }
            guard size.width > 32 && size.height > 32 else {
                continue
            }
            hasAny = true
            if let windowID = windowID(for: window) {
                ids.insert(windowID)
            }
        }
        return OpenNormalWindows(ids: ids, hasAny: hasAny)
    }

    func restore(_ token: FocusToken) -> Bool {
        focus(applicationElement: token.applicationElement, windowElement: token.windowElement)
    }

    private func preferredMatchingWindow(from candidates: [AXUIElement]) -> AXUIElement? {
        guard candidates.count > 1 else {
            return candidates.first
        }
        if let standardVisible = candidates.first(where: { window in
            booleanAttribute(kAXMinimizedAttribute, from: window) != true &&
                stringAttribute(kAXSubroleAttribute, from: window) == kAXStandardWindowSubrole
        }) {
            return standardVisible
        }
        if let visible = candidates.first(where: { window in
            booleanAttribute(kAXMinimizedAttribute, from: window) != true
        }) {
            return visible
        }
        return candidates.first
    }

    private func focus(applicationElement: AXUIElement, windowElement: AXUIElement?) -> Bool {
        var restoredWindow = false
        if let windowElement {
            let mainWindowSet = AXUIElementSetAttributeValue(
                windowElement,
                kAXMainAttribute as CFString,
                kCFBooleanTrue
            ) == .success
            let selectedWindow = AXUIElementSetAttributeValue(
                applicationElement,
                kAXFocusedWindowAttribute as CFString,
                windowElement
            ) == .success
            let focusedWindow = AXUIElementSetAttributeValue(
                windowElement,
                kAXFocusedAttribute as CFString,
                kCFBooleanTrue
            ) == .success
            let raisedWindow = AXUIElementPerformAction(
                windowElement,
                kAXRaiseAction as CFString
            ) == .success
            restoredWindow = mainWindowSet || selectedWindow || focusedWindow || raisedWindow
        }

        let focusedApplication = AXUIElementSetAttributeValue(
            applicationElement,
            kAXFrontmostAttribute as CFString,
            kCFBooleanTrue
        ) == .success
        return restoredWindow || focusedApplication
    }

    private func focusedWindow(of applicationElement: AXUIElement) -> AXUIElement? {
        windowElementAttribute(kAXFocusedWindowAttribute, from: applicationElement)
    }

    private func mainWindow(of applicationElement: AXUIElement) -> AXUIElement? {
        windowElementAttribute(kAXMainWindowAttribute, from: applicationElement)
    }

    private func firstNormalWindow(of applicationElement: AXUIElement) -> AXUIElement? {
        windows(of: applicationElement).first { window in
            guard booleanAttribute(kAXMinimizedAttribute, from: window) != true,
                  stringAttribute(kAXRoleAttribute, from: window) == kAXWindowRole,
                  let size = sizeAttribute(kAXSizeAttribute, from: window) else {
                return false
            }
            return size.width > 32 && size.height > 32
        }
    }

    private func windowElementAttribute(_ attribute: String, from element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            attribute as CFString,
            &value
        ) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private func windows(of applicationElement: AXUIElement) -> [AXUIElement] {
        windowElements(of: applicationElement) ?? []
    }

    private func windowElements(of applicationElement: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            applicationElement,
            kAXWindowsAttribute as CFString,
            &value
        ) == .success,
              let windows = value as? [AXUIElement] else {
            return nil
        }
        return windows
    }

    private func booleanAttribute(_ attribute: String, from element: AXUIElement) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return (value as? NSNumber)?.boolValue
    }

    private func stringAttribute(_ attribute: String, from element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private func windowID(for window: AXUIElement) -> WindowID? {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, "AXWindowNumber" as CFString, &value) == .success,
           let number = value as? NSNumber {
            return number.uint32Value
        }

        guard let getWindowID else {
            return nil
        }
        var windowID = CGWindowID(0)
        return getWindowID(window, &windowID) == .success ? windowID : nil
    }

    private func displayID(for window: AXUIElement, displays: [DisplayInfo]) -> String? {
        guard let position = pointAttribute(kAXPositionAttribute, from: window),
              let size = sizeAttribute(kAXSizeAttribute, from: window) else {
            return nil
        }
        let center = CGPoint(x: position.x + size.width / 2, y: position.y + size.height / 2)
        return displays.first { display in
            guard let rawDisplayID = UInt32(display.id) else {
                return false
            }
            return CGDisplayBounds(CGDirectDisplayID(rawDisplayID)).contains(center)
        }?.id
    }

    private func pointAttribute(_ attribute: String, from element: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
    }

    private func sizeAttribute(_ attribute: String, from element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
    }
}
