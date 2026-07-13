import ApplicationServices
import CoreGraphics
import Foundation

final class SwitcherWindowFocusService {
    struct FocusToken {
        fileprivate let applicationElement: AXUIElement
        fileprivate let windowElement: AXUIElement?
        let displayID: String?
    }

    func capture(processID: pid_t, displays: [DisplayInfo]) -> FocusToken {
        let applicationElement = AXUIElementCreateApplication(processID)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(
            applicationElement,
            kAXFocusedWindowAttribute as CFString,
            &value
        )
        let windowElement: AXUIElement?
        if result == .success,
           let value,
           CFGetTypeID(value) == AXUIElementGetTypeID() {
            windowElement = (value as! AXUIElement)
        } else {
            windowElement = nil
        }
        return FocusToken(
            applicationElement: applicationElement,
            windowElement: windowElement,
            displayID: windowElement.flatMap { displayID(for: $0, displays: displays) }
        )
    }

    func restore(_ token: FocusToken) -> Bool {
        var restoredWindow = false
        if let windowElement = token.windowElement {
            let selectedWindow = AXUIElementSetAttributeValue(
                token.applicationElement,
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
            restoredWindow = selectedWindow || focusedWindow || raisedWindow
        }

        let focusedApplication = AXUIElementSetAttributeValue(
            token.applicationElement,
            kAXFrontmostAttribute as CFString,
            kCFBooleanTrue
        ) == .success
        return restoredWindow || focusedApplication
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
