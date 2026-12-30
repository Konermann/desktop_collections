import ApplicationServices
import CoreGraphics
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

    func capture(processID: pid_t, displays: [DisplayInfo]) -> FocusToken {
        let applicationElement = AXUIElementCreateApplication(processID)
        let windowElement = focusedWindow(of: applicationElement)
        return FocusToken(
            applicationElement: applicationElement,
            windowElement: windowElement,
            windowID: windowElement?.windowID,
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
        let matchingWindows = (applicationElement.elements(kAXWindowsAttribute) ?? []).filter { element in
            element.windowID.map(windowIDs.contains) == true
        }
        guard let window = preferredMatchingWindow(from: matchingWindows) else {
            return false
        }

        return focus(applicationElement: applicationElement, windowElement: window)
    }

    func focusedWindowID(processID: pid_t) -> WindowID? {
        let applicationElement = AXUIElementCreateApplication(processID)
        if let focused = focusedWindow(of: applicationElement),
           let id = focused.windowID {
            return id
        }
        if let main = mainWindow(of: applicationElement),
           let id = main.windowID {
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
           let id = focused.windowID,
           windowIDs.contains(id) {
            return true
        }
        if let main = mainWindow(of: applicationElement),
           let id = main.windowID,
           windowIDs.contains(id) {
            return true
        }
        return false
    }

    func openNormalWindows(processID: pid_t) -> OpenNormalWindows? {
        let applicationElement = AXUIElementCreateApplication(processID)
        guard let windows = applicationElement.elements(kAXWindowsAttribute) else {
            return nil
        }
        var ids: Set<WindowID> = []
        var hasAny = false
        for window in windows {
            guard window.boolean(kAXMinimizedAttribute) != true,
                  window.string(kAXRoleAttribute) == kAXWindowRole,
                  let size = window.size(kAXSizeAttribute) else {
                continue
            }
            guard size.width > 32 && size.height > 32 else {
                continue
            }
            hasAny = true
            if let windowID = window.windowID {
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
            window.boolean(kAXMinimizedAttribute) != true &&
                window.string(kAXSubroleAttribute) == kAXStandardWindowSubrole
        }) {
            return standardVisible
        }
        if let visible = candidates.first(where: { window in
            window.boolean(kAXMinimizedAttribute) != true
        }) {
            return visible
        }
        return candidates.first
    }

    private func focus(applicationElement: AXUIElement, windowElement: AXUIElement?) -> Bool {
        var restoredWindow = false
        if let windowElement {
            let results = [
                windowElement.set(kAXMainAttribute, to: kCFBooleanTrue),
                applicationElement.set(kAXFocusedWindowAttribute, to: windowElement),
                windowElement.set(kAXFocusedAttribute, to: kCFBooleanTrue),
                windowElement.perform(kAXRaiseAction)
            ]
            restoredWindow = results.contains(true)
        }

        let focusedApplication = applicationElement.set(kAXFrontmostAttribute, to: kCFBooleanTrue)
        return restoredWindow || focusedApplication
    }

    private func focusedWindow(of applicationElement: AXUIElement) -> AXUIElement? {
        applicationElement.element(kAXFocusedWindowAttribute)
    }

    private func mainWindow(of applicationElement: AXUIElement) -> AXUIElement? {
        applicationElement.element(kAXMainWindowAttribute)
    }

    private func firstNormalWindow(of applicationElement: AXUIElement) -> AXUIElement? {
        (applicationElement.elements(kAXWindowsAttribute) ?? []).first { window in
            guard window.boolean(kAXMinimizedAttribute) != true,
                  window.string(kAXRoleAttribute) == kAXWindowRole,
                  let size = window.size(kAXSizeAttribute) else {
                return false
            }
            return size.width > 32 && size.height > 32
        }
    }

    private func displayID(for window: AXUIElement, displays: [DisplayInfo]) -> String? {
        guard let position = window.point(kAXPositionAttribute),
              let size = window.size(kAXSizeAttribute) else {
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
}
