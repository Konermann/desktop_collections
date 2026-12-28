import AppKit
import CoreGraphics
import Foundation

struct SpacesWindowMetadata: Equatable {
    let id: WindowID
    let applicationName: String
    let processID: pid_t?
    let title: String?
    let layer: Int?
    let isOnScreen: Bool?
    let bounds: CGRect?

    var isApplicationWindow: Bool {
        layer == 0 && processID != nil
    }

    var selectionTitle: String {
        let windowTitle = title?
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let suffix = windowTitle.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled window"
        let value = "\(id) | \(applicationName) | \(suffix)"
        guard value.count > 180 else {
            return value
        }
        return String(value.prefix(177)) + "..."
    }
}

final class SpacesWindowMetadataResolver {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func allWindows() -> [SpacesWindowMetadata] {
        guard let descriptions = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }
        return metadata(from: descriptions)
    }

    func windows(for ids: [WindowID]) -> [SpacesWindowMetadata] {
        guard !ids.isEmpty else {
            return []
        }

        let requested = CGWindowListCreateDescriptionFromArray(ids.map(NSNumber.init(value:)) as CFArray)
            as? [[String: Any]] ?? []
        var descriptionsByID = requested.reduce(into: [WindowID: [String: Any]]()) { result, description in
            if let id = windowID(from: description) {
                result[id] = description
            }
        }

        if descriptionsByID.count < ids.count,
           let allDescriptions = CGWindowListCopyWindowInfo(
               [.optionAll, .excludeDesktopElements],
               kCGNullWindowID
           ) as? [[String: Any]] {
            let requestedIDs = Set(ids)
            for description in allDescriptions {
                guard let id = windowID(from: description),
                      requestedIDs.contains(id),
                      descriptionsByID[id] == nil else {
                    continue
                }
                descriptionsByID[id] = description
            }
        }

        var names: [pid_t: String] = [:]
        return ids.map { id in
            descriptionsByID[id].map { metadata(from: $0, &names) } ?? SpacesWindowMetadata(
                id: id,
                applicationName: "Unknown or closed window",
                processID: nil,
                title: nil,
                layer: nil,
                isOnScreen: nil,
                bounds: nil
            )
        }
    }

    private func metadata(from descriptions: [[String: Any]]) -> [SpacesWindowMetadata] {
        var names: [pid_t: String] = [:]
        return descriptions.compactMap { description in
            guard windowID(from: description) != nil else {
                return nil
            }
            return metadata(from: description, &names)
        }
    }

    /// - Parameter names: The apps that are already known. Most have many windows, and macOS is slow to answer.
    private func metadata(from description: [String: Any], _ names: inout [pid_t: String]) -> SpacesWindowMetadata {
        let id = windowID(from: description) ?? 0
        let processID = intValue(description[kCGWindowOwnerPID as String]).map(pid_t.init)
        let ownerName = description[kCGWindowOwnerName as String] as? String
        let applicationName: String
        if let known = processID.flatMap({ names[$0] }) {
            applicationName = known
        } else if let processID,
                  let application = NSRunningApplication(processIdentifier: processID) {
            applicationName = app.switcherCoordinator.appIdentityLookupController.switcherAppName(for: application)
            names[processID] = applicationName
        } else {
            applicationName = ownerName ?? "Unknown process"
        }

        return SpacesWindowMetadata(
            id: id,
            applicationName: applicationName,
            processID: processID,
            title: description[kCGWindowName as String] as? String,
            layer: intValue(description[kCGWindowLayer as String]),
            isOnScreen: boolValue(description[kCGWindowIsOnscreen as String]),
            bounds: bounds(from: description[kCGWindowBounds as String])
        )
    }

    private func windowID(from description: [String: Any]) -> WindowID? {
        guard let value = description[kCGWindowNumber as String] else {
            return nil
        }
        if let number = value as? NSNumber {
            return number.uint32Value
        }
        return (value as? UInt32) ?? (value as? Int).flatMap { WindowID(exactly: $0) }
    }

    private func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        return value as? Int
    }

    private func boolValue(_ value: Any?) -> Bool? {
        if let number = value as? NSNumber {
            return number.boolValue
        }
        return value as? Bool
    }

    private func bounds(from value: Any?) -> CGRect? {
        guard let dictionary = value as? [String: Any],
              let x = cgFloatValue(dictionary["X"]),
              let y = cgFloatValue(dictionary["Y"]),
              let width = cgFloatValue(dictionary["Width"]),
              let height = cgFloatValue(dictionary["Height"]) else {
            return nil
        }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private func cgFloatValue(_ value: Any?) -> CGFloat? {
        if let number = value as? NSNumber {
            return CGFloat(number.doubleValue)
        }
        return value as? CGFloat
    }
}
