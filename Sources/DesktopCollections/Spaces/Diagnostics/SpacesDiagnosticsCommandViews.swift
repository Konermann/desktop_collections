import AppKit
import Foundation

struct SpacesDiagnosticsCommandControls {
    let view: NSStackView
    let buttons: [SpacesCommand: NSButton]
}

enum SpacesDiagnosticsCommandViewFactory {
    static func makeCapabilityLegend() -> NSStackView {
        let row = horizontalRow()
        row.spacing = 14
        for reliability in [
            SpacesCommandReliability.available,
            .experimental,
            .knownIssue,
            .unavailable
        ] {
            let item = horizontalRow()
            item.spacing = 4
            let imageView = NSImageView(image: statusImage(for: reliability))
            imageView.contentTintColor = statusColor(for: reliability)
            imageView.translatesAutoresizingMaskIntoConstraints = false
            imageView.widthAnchor.constraint(equalToConstant: 14).isActive = true
            imageView.heightAnchor.constraint(equalToConstant: 14).isActive = true
            item.addArrangedSubview(imageView)
            item.addArrangedSubview(copyableLabel(reliability.title))
            row.addArrangedSubview(item)
        }
        return row
    }

    static func makeCommandSections(target: AnyObject, action: Selector) -> SpacesDiagnosticsCommandControls {
        let sections: [(String, [SpacesCommand])] = [
            ("Inspect Spaces", [
                .refresh, .screensHaveSeparateSpaces, .focusedSpace,
                .allSpaces, .activeSpaces, .spacesForScreen,
                .activeSpaceOnScreen, .spaceDisplay, .spaceType,
                .dataManagedDisplaySpaces
            ]),
            ("Inspect Windows", [
                .windowsForSpace, .windowSpaces, .moveWindowToSpace,
                .placementLog
            ]),
            ("Mission Control", [
                .toggleMissionControl, .openMissionControl, .closeMissionControl,
                .missionControlSpaceNames, .addSpaceToScreen, .gotoSpace,
                .removeSpace, .toggleShowDesktop, .toggleAppExpose, .toggleLaunchPad
            ]),
            ("Diagnostics", [
                .dataMissionControlAXUIElementData, .saveMissionControlWaitTime,
                .startWatcher, .stopWatcher
            ])
        ]

        let container = NSStackView()
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 8
        var buttons: [SpacesCommand: NSButton] = [:]

        for (title, commands) in sections {
            container.addArrangedSubview(sectionTitle(title))
            let grid = makeCommandGrid(commands, target: target, action: action, buttons: &buttons)
            container.addArrangedSubview(grid)
            grid.widthAnchor.constraint(equalTo: container.widthAnchor).isActive = true
        }
        return SpacesDiagnosticsCommandControls(view: container, buttons: buttons)
    }

    static func configure(
        _ button: NSButton,
        command: SpacesCommand,
        capability: SpacesCommandCapability
    ) {
        button.image = statusImage(for: capability.reliability)
        button.contentTintColor = statusColor(for: capability.reliability)
        button.isEnabled = capability.isEnabled
        button.toolTip = "\(capability.reliability.title): \(capability.detail)\n\n\(SpacesCommandPresentation.tooltip(for: command))"
        button.setAccessibilityHelp(button.toolTip)
    }

    private static func makeCommandGrid(
        _ commands: [SpacesCommand],
        target: AnyObject,
        action: Selector,
        buttons: inout [SpacesCommand: NSButton]
    ) -> NSStackView {
        let grid = NSStackView()
        grid.orientation = .vertical
        grid.alignment = .leading
        grid.spacing = 8

        for offset in stride(from: 0, to: commands.count, by: 3) {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.distribution = .fillEqually
            row.spacing = 8
            for column in 0..<3 {
                let commandIndex = offset + column
                if commands.indices.contains(commandIndex) {
                    let command = commands[commandIndex]
                    let button = NSButton(title: command.title, target: target, action: action)
                    button.bezelStyle = .rounded
                    button.identifier = NSUserInterfaceItemIdentifier(command.rawValue)
                    button.imagePosition = .imageLeading
                    button.lineBreakMode = .byTruncatingTail
                    row.addArrangedSubview(button)
                    buttons[command] = button
                } else {
                    row.addArrangedSubview(NSView())
                }
            }
            grid.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true
        }
        return grid
    }

    private static func statusImage(for reliability: SpacesCommandReliability) -> NSImage {
        let name: String
        switch reliability {
        case .available:
            name = "checkmark.circle.fill"
        case .experimental:
            name = "exclamationmark.triangle.fill"
        case .knownIssue:
            name = "exclamationmark.octagon.fill"
        case .unavailable:
            name = "xmark.circle.fill"
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: reliability.title) ?? NSImage()
    }

    private static func statusColor(for reliability: SpacesCommandReliability) -> NSColor {
        switch reliability {
        case .available:
            return .systemGreen
        case .experimental:
            return .systemOrange
        case .knownIssue, .unavailable:
            return .systemRed
        }
    }
}

enum SpacesCommandPresentation {
    static func tooltip(for command: SpacesCommand) -> String {
        switch command {
        case .refresh: return "Refresh choices, capability states, and the current spaces summary."
        case .screensHaveSeparateSpaces: return "Report whether macOS gives each display its own set of spaces."
        case .dataManagedDisplaySpaces: return "Print raw SLSCopyManagedDisplaySpaces data."
        case .dataMissionControlAXUIElementData: return "Open Mission Control and print the relevant Dock Accessibility tree."
        case .focusedSpace: return "Print the currently focused space ID."
        case .spacesForScreen: return "Print all spaces for the selected screen."
        case .activeSpaceOnScreen: return "Print the active space on the selected screen."
        case .activeSpaces: return "Print active spaces for all screens."
        case .allSpaces: return "Print every known space grouped by display UUID."
        case .spaceDisplay: return "Find which display owns the entered Space ID."
        case .spaceType: return "Print whether the entered Space ID is a user or fullscreen space."
        case .windowsForSpace: return "List windows for the entered Space ID with app, title, process, and visibility metadata."
        case .windowSpaces: return "List the human-readable spaces containing the chosen window."
        case .moveWindowToSpace: return "Attempt to move the chosen window to the entered Space ID and verify the result."
        case .placementLog: return "Print the Desktop Collections app switcher window placement diagnostic log."
        case .toggleShowDesktop: return "Ask Dock to toggle Show Desktop."
        case .toggleMissionControl: return "Ask Dock to toggle Mission Control."
        case .openMissionControl: return "Open Mission Control if it is closed."
        case .closeMissionControl: return "Close Mission Control if it is open."
        case .toggleAppExpose: return "Ask Dock to toggle App Expose."
        case .toggleLaunchPad: return "Ask Dock to toggle Launchpad on macOS versions that still provide it."
        case .missionControlSpaceNames: return "Read Mission Control Accessibility labels for spaces."
        case .addSpaceToScreen: return "Add a new space to the selected screen through Mission Control."
        case .gotoSpace: return "Switch to the entered Space ID through Mission Control."
        case .removeSpace: return "Remove the entered Space ID through Mission Control."
        case .saveMissionControlWaitTime: return "Save the Mission Control wait time to Desktop Collections settings."
        case .startWatcher: return "Start watching active space changes and print focused Space IDs."
        case .stopWatcher: return "Stop watching active space changes."
        }
    }
}
