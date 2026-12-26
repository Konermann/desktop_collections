import ApplicationServices
import CoreGraphics
import Darwin
import Foundation

private typealias WindowIDFunction = @convention(c) (
    AXUIElement,
    UnsafeMutablePointer<CGWindowID>
) -> AXError

private let copyWindowID: WindowIDFunction? = dlsym(
    UnsafeMutableRawPointer(bitPattern: -2),
    "_AXUIElementGetWindow"
).map { unsafeBitCast($0, to: WindowIDFunction.self) }

/// Short access to other apps through the Accessibility API. Every call waits for the other app.
extension AXUIElement {
    /// A frozen app must not freeze the switcher too. The system default is six seconds per call.
    static func limitWaitingForOtherApps(to seconds: Float = 0.5) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds)
    }

    /// For the Dock, which answers late while it animates Mission Control.
    static func waitingLonger<Result>(_ work: () throws -> Result) rethrows -> Result {
        limitWaitingForOtherApps(to: 3)
        defer { limitWaitingForOtherApps() }
        return try work()
    }

    func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success ? value : nil
    }

    func string(_ attribute: String) -> String? {
        value(attribute) as? String
    }

    func integer(_ attribute: String) -> Int? {
        (value(attribute) as? NSNumber)?.intValue
    }

    func boolean(_ attribute: String) -> Bool? {
        (value(attribute) as? NSNumber)?.boolValue
    }

    func element(_ attribute: String) -> AXUIElement? {
        guard let value = value(attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    func elements(_ attribute: String) -> [AXUIElement]? {
        value(attribute) as? [AXUIElement]
    }

    func point(_ attribute: String) -> CGPoint? {
        var point = CGPoint.zero
        return geometry(attribute, type: .cgPoint, into: &point) ? point : nil
    }

    func size(_ attribute: String) -> CGSize? {
        var size = CGSize.zero
        return geometry(attribute, type: .cgSize, into: &size) ? size : nil
    }

    var windowID: WindowID? {
        var windowID = CGWindowID(0)
        if let copyWindowID, copyWindowID(self, &windowID) == .success {
            return windowID
        }
        return (value("AXWindowNumber") as? NSNumber)?.uint32Value
    }

    @discardableResult
    func set(_ attribute: String, to value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(self, attribute as CFString, value) == .success
    }

    /// A busy app answers too late but still runs the action, so a timeout counts as done.
    /// Trying another way after a timeout would run it twice.
    @discardableResult
    func perform(_ action: String) -> Bool {
        let result = AXUIElementPerformAction(self, action as CFString)
        return result == .success || result == .cannotComplete
    }

    private func geometry(_ attribute: String, type: AXValueType, into result: UnsafeMutableRawPointer) -> Bool {
        guard let value = value(attribute), CFGetTypeID(value) == AXValueGetTypeID() else {
            return false
        }
        return AXValueGetValue(value as! AXValue, type, result)
    }
}
