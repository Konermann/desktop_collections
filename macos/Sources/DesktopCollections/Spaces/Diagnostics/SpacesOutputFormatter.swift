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

    func formattedWindowsForSpace(_ spaceID: SpaceID) throws -> String {
        let windowIDs = try app.spacesAPI.windowsForSpace(spaceID)
        let windows = app.spacesWindowMetadataResolver.windows(for: windowIDs)
        let applicationWindows = windows.filter(\.isApplicationWindow).sorted(by: sortWindows)
        let auxiliaryWindows = windows.filter { !$0.isApplicationWindow }.sorted(by: sortWindows)

        var lines = ["Windows on \(try formattedSpaceDescription(spaceID))", ""]
        appendWindowSection(
            title: "Application windows",
            windows: applicationWindows,
            to: &lines
        )
        appendWindowSection(
            title: "Auxiliary WindowServer surfaces",
            windows: auxiliaryWindows,
            to: &lines
        )
        lines.append("Note: macOS reports overlays, tooltips, off-screen surfaces, and system UI as windows too. The application section is usually the useful part.")
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func formattedWindowSpaces(_ windowID: WindowID) throws -> String {
        let metadata = app.spacesWindowMetadataResolver.windows(for: [windowID]).first
        let spaceIDs = try app.spacesAPI.windowSpaces(windowID)
        var lines = ["Window", formattedWindow(metadata, fallbackID: windowID), "", "Spaces"]
        if spaceIDs.isEmpty {
            lines.append("  No spaces reported. The window may be minimized, transient, closed, or unsupported by the private API.")
        } else {
            for spaceID in spaceIDs {
                lines.append("  \(try formattedSpaceDescription(spaceID))")
            }
        }
        return lines.joined(separator: "\n")
    }

    func formattedWindowSummary(_ windowID: WindowID) -> String {
        let metadata = app.spacesWindowMetadataResolver.windows(for: [windowID]).first
        return formattedWindow(metadata, fallbackID: windowID)
    }

    func formattedSpaceIDs(_ spaceIDs: [SpaceID]?) -> String {
        guard let spaceIDs else {
            return "Unknown"
        }
        guard !spaceIDs.isEmpty else {
            return "None reported"
        }
        return spaceIDs.map { spaceID in
            (try? formattedSpaceDescription(spaceID)) ?? "Space ID \(spaceID)"
        }.joined(separator: "\n  ")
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
            return "\(monitorDisplayLabel(for: screen)) [Main]"
        }

        if let screen = NSScreen.screens.first(where: { screen in
            guard let displayID = screenCGDisplayID(screen),
                  let uuid = displayUUIDString(for: displayID) else {
                return false
            }
            return uuid == identifier
        }) {
            return "\(monitorDisplayLabel(for: screen)) [\(identifier)]"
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

    private func appendWindowSection(
        title: String,
        windows: [SpacesWindowMetadata],
        to lines: inout [String]
    ) {
        lines.append("\(title) (\(windows.count))")
        if windows.isEmpty {
            lines.append("  None")
        } else {
            for window in windows {
                lines.append(formattedWindow(window, fallbackID: window.id))
            }
        }
        lines.append("")
    }

    private func formattedWindow(_ window: SpacesWindowMetadata?, fallbackID: WindowID) -> String {
        guard let window else {
            return "  ID \(fallbackID)\n    Unknown or closed window"
        }

        var lines = ["  ID \(window.id)"]
        let process = window.processID.map { " (PID \($0))" } ?? ""
        lines.append("    App: \(window.applicationName)\(process)")
        let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = title.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled"
        lines.append("    Window: \(displayTitle)")

        var state: [String] = []
        if let layer = window.layer {
            state.append(layer == 0 ? "normal layer" : "layer \(layer)")
        }
        if let isOnScreen = window.isOnScreen {
            state.append(isOnScreen ? "on screen" : "off screen")
        }
        if let bounds = window.bounds {
            state.append(
                "frame \(Int(bounds.width))x\(Int(bounds.height)) at \(Int(bounds.minX)),\(Int(bounds.minY))"
            )
        }
        if !state.isEmpty {
            lines.append("    State: \(state.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    private func formattedSpaceDescription(_ spaceID: SpaceID) throws -> String {
        for (displayIndex, display) in app.displays.enumerated() {
            if let desktopNumber = app.desktopSpaceIDByDisplayID[display.id]?.first(where: { $0.value == spaceID })?.key {
                let activeSuffix = try app.spacesAPI.activeSpaces().values.contains(spaceID) ? ", active" : ""
                return "\(app.workspaceNaming.monitorLabel(forDisplayAt: displayIndex)) " +
                    "\(app.workspaceNaming.desktopLabel(desktopNumber)) " +
                    "(Space ID \(spaceID)\(activeSuffix))"
            }
        }

        for (displayIndex, display) in try app.spacesAPI.managedDisplaySpaces().enumerated() {
            guard let spaceIndex = display.spaces.firstIndex(where: { $0.id == spaceID }) else {
                continue
            }
            let activeSuffix = display.currentSpaceID == spaceID ? ", active" : ""
            return "\(app.workspaceNaming.monitorLabel(forDisplayAt: displayIndex)) " +
                "Space \(spaceIndex + 1) (ID \(spaceID)\(activeSuffix))"
        }
        return "Unknown display (Space ID \(spaceID))"
    }

    private func sortWindows(_ lhs: SpacesWindowMetadata, _ rhs: SpacesWindowMetadata) -> Bool {
        let appComparison = lhs.applicationName.localizedStandardCompare(rhs.applicationName)
        if appComparison != .orderedSame {
            return appComparison == .orderedAscending
        }
        let titleComparison = (lhs.title ?? "").localizedStandardCompare(rhs.title ?? "")
        if titleComparison != .orderedSame {
            return titleComparison == .orderedAscending
        }
        return lhs.id < rhs.id
    }

    private func monitorDisplayLabel(for screen: NSScreen) -> String {
        guard let screenIndex = NSScreen.screens.firstIndex(where: { $0 === screen }),
              app.displays.indices.contains(screenIndex) else {
            return monitorLabel(for: screen)
        }
        return app.workspaceNaming.monitorLabel(
            forDisplayAt: screenIndex,
            includeSystemNameForCustom: true
        )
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
