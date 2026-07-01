import AppKit
import CoreGraphics
import Foundation

final class SpacesOutputFormatter {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func formattedSpacesOverview(includeMissionControlNames: Bool) throws -> String {
        let displays = try app.spacesAPI.managedDisplaySpaces()
        let names = includeMissionControlNames
            ? (try? app.spacesAPI.missionControlSpaceNames(
                closeMissionControl: app.spacesDiagnosticsController.shouldCloseMissionControlAfterCommand()
            ))
            : nil
        let focusedSpace = try? app.spacesAPI.focusedSpace()

        var lines: [String] = []
        lines.append("screensHaveSeparateSpaces = \(app.spacesAPI.screensHaveSeparateSpaces())")
        if let focusedSpace {
            lines.append("focusedSpace = \(focusedSpace)")
        }
        lines.append("")

        for display in displays {
            lines.append("\(displayTitle(forManagedDisplayIdentifier: display.displayIdentifier))")
            if display.spaces.isEmpty {
                lines.append("  No spaces")
                continue
            }

            for (index, space) in display.spaces.enumerated() {
                let activeMarker = display.currentSpaceID == space.id ? "*" : " "
                let focusedMarker = focusedSpace == space.id ? " focused" : ""
                let name = names?[displayNameLookupKey(forManagedDisplayIdentifier: display.displayIdentifier)]?[space.id]
                    ?? "Space \(index + 1)"
                lines.append("  \(activeMarker) \(name): id=\(space.id), type=\(space.kind.displayName)\(focusedMarker)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func formattedSelectedScreenSpaces() throws -> String {
        let spaces = try app.spacesAPI.spacesForScreen(app.spacesDiagnosticsController.selectedSpaceScreenSpecifier())
        let displayTitle = app.settingsUI.spacesScreenPopup.selectedItem?.title ?? "Selected Screen"
        var lines = ["\(displayTitle)"]
        for (index, spaceID) in spaces.enumerated() {
            let kind = (try? app.spacesAPI.spaceType(spaceID).displayName) ?? "unknown"
            lines.append("  Space \(index + 1): id=\(spaceID), type=\(kind)")
        }
        return lines.joined(separator: "\n")
    }

    func formattedActiveSpaces() throws -> String {
        let activeSpaces = try app.spacesAPI.activeSpaces()
        guard !activeSpaces.isEmpty else {
            return "No active spaces found."
        }

        return activeSpaces
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { display, spaceID in
                "\(displayTitle(forManagedDisplayIdentifier: display)): activeSpace=\(spaceID)"
            }
            .joined(separator: "\n")
    }

    func formattedSpaceNames(_ names: [String: [SpaceID: String]]) -> String {
        guard !names.isEmpty else {
            return "No Mission Control space names found."
        }

        var lines: [String] = []
        for display in names.keys.sorted() {
            lines.append(displayTitle(forManagedDisplayIdentifier: display))
            for spaceID in names[display]?.keys.sorted() ?? [] {
                lines.append("  \(spaceID): \(names[display]?[spaceID] ?? "Space")")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func displayTitle(forManagedDisplayIdentifier identifier: String) -> String {
        if identifier == "Main",
           let screen = NSScreen.main {
            return "\(monitorLabel(for: screen)) [Main]"
        }

        if let screen = NSScreen.screens.first(where: { screen in
            guard let displayID = screenCGDisplayID(screen),
                  let uuid = displayUUIDString(for: displayID) else {
                return false
            }
            return uuid == identifier
        }) {
            return "\(monitorLabel(for: screen)) [\(identifier)]"
        }

        return "Display [\(identifier)]"
    }

    func displayNameLookupKey(forManagedDisplayIdentifier identifier: String) -> String {
        if identifier == "Main",
           let screen = NSScreen.main,
           let displayID = screenCGDisplayID(screen),
           let uuid = displayUUIDString(for: displayID) {
            return uuid
        }
        return identifier
    }

    func jsonString(_ object: Any) throws -> String {
        guard JSONSerialization.isValidJSONObject(object) else {
            return String(describing: object)
        }
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        return String(data: data, encoding: .utf8) ?? String(describing: object)
    }

    func describeAXNode(_ node: MissionControlAXNode, indent: String = "") -> String {
        var parts: [String] = []
        if let identifier = node.identifier {
            parts.append("id=\(identifier)")
        }
        if let role = node.role {
            parts.append("role=\(role)")
        }
        if let subrole = node.subrole {
            parts.append("subrole=\(subrole)")
        }
        if let description = node.description {
            parts.append("description=\(description)")
        }
        if let displayID = node.displayID {
            parts.append("displayID=\(displayID)")
        }

        var lines = ["\(indent)\(parts.isEmpty ? "AXElement" : parts.joined(separator: " "))"]
        for child in node.children {
            lines.append(describeAXNode(child, indent: indent + "  "))
        }
        return lines.joined(separator: "\n")
    }

    func screenCGDisplayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    func displayUUIDString(for displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid) else {
            return nil
        }
        return string as String
    }
}
