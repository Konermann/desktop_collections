import AppKit
import CoreGraphics
import Foundation

extension AppDelegate {
    func makeSpacesTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("Hammerspoon Spaces API"))

        let optionsRow = horizontalRow()
        spacesScreenPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        spacesScreenPopup.widthAnchor.constraint(equalToConstant: 260).isActive = true
        spacesScreenPopup.toolTip = "Screen used by screen-specific space commands."

        spacesSpaceIDField = NSTextField(string: "")
        spacesSpaceIDField.placeholderString = "Space ID"
        spacesSpaceIDField.widthAnchor.constraint(equalToConstant: 120).isActive = true
        spacesSpaceIDField.toolTip = "Space ID for space-specific commands like Go To Space, Remove Space, Space Type, or Windows For Space."

        spacesWindowIDField = NSTextField(string: "")
        spacesWindowIDField.placeholderString = "Window ID"
        spacesWindowIDField.widthAnchor.constraint(equalToConstant: 120).isActive = true
        spacesWindowIDField.toolTip = "Window ID for window-specific commands like Window Spaces or Move Window To Space."

        spacesForceMoveCheckbox = NSButton(checkboxWithTitle: "Force", target: nil, action: nil)
        spacesForceMoveCheckbox.toolTip = "Allow moving windows even when the source or target space is not a normal user space."

        spacesCloseMissionControlCheckbox = NSButton(checkboxWithTitle: "Close MC", target: nil, action: nil)
        spacesCloseMissionControlCheckbox.state = .on
        spacesCloseMissionControlCheckbox.toolTip = "Close Mission Control after commands that need it."

        spacesWaitTimeField = NSTextField(string: String(format: "%.2f", spacesAPI.missionControlWaitTime))
        spacesWaitTimeField.widthAnchor.constraint(equalToConstant: 64).isActive = true
        spacesWaitTimeField.toolTip = "Seconds to wait after opening Mission Control before Accessibility commands inspect it."

        optionsRow.addArrangedSubview(spacesScreenPopup)
        optionsRow.addArrangedSubview(spacesSpaceIDField)
        optionsRow.addArrangedSubview(spacesWindowIDField)
        optionsRow.addArrangedSubview(spacesForceMoveCheckbox)
        optionsRow.addArrangedSubview(spacesCloseMissionControlCheckbox)
        optionsRow.addArrangedSubview(formLabel("MC Wait"))
        optionsRow.addArrangedSubview(spacesWaitTimeField)
        stack.addArrangedSubview(optionsRow)

        let outputHeaderRow = horizontalRow()
        outputHeaderRow.addArrangedSubview(sectionTitle("Output"))

        let outputHeaderSpacer = NSView()
        outputHeaderSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        outputHeaderRow.addArrangedSubview(outputHeaderSpacer)

        spacesCopyOutputButton = NSButton(title: "Copy Output", target: self, action: #selector(copySpacesOutput(_:)))
        spacesCopyOutputButton.bezelStyle = .rounded
        spacesCopyOutputButton.toolTip = "Copy the current Spaces API output to the clipboard."
        outputHeaderRow.addArrangedSubview(spacesCopyOutputButton)
        stack.addArrangedSubview(outputHeaderRow)

        let scrollView = NSTextView.scrollableTextView()
        scrollView.borderType = .bezelBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.widthAnchor.constraint(equalToConstant: 900).isActive = true
        scrollView.heightAnchor.constraint(equalToConstant: 260).isActive = true

        spacesOutputView = scrollView.documentView as? NSTextView ?? NSTextView()
        spacesOutputView.isEditable = false
        spacesOutputView.isSelectable = true
        spacesOutputView.isHorizontallyResizable = true
        spacesOutputView.isVerticallyResizable = true
        spacesOutputView.autoresizingMask = [.width]
        spacesOutputView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        spacesOutputView.textContainerInset = NSSize(width: 8, height: 8)
        spacesOutputView.textContainer?.containerSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        spacesOutputView.textContainer?.widthTracksTextView = false
        stack.addArrangedSubview(scrollView)

        let commandGrid = NSGridView(views: commandRows())
        commandGrid.rowSpacing = 8
        commandGrid.columnSpacing = 8
        commandGrid.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(commandGrid)

        refreshSpacesScreenPopup()
        setSpacesOutput("Ready.\n\nPress Refresh or All Spaces to print the current spaces state here.")
        return makeTabContainer(stack)
    }

    @objc func performSpacesCommand(_ sender: Any?) {
        guard let button = sender as? NSButton,
              let rawValue = button.identifier?.rawValue,
              let command = SpacesCommand(rawValue: rawValue) else {
            return
        }

        dispatch(command)
    }

    func dispatch(_ command: SpacesCommand) {
        do {
            applyMissionControlWaitTime()
            let output = try runSpacesCommand(command)
            setSpacesOutput(renderSpacesOutput(command: command, output: output))
            setStatus("\(command.title) output updated.")
        } catch {
            let message = error.localizedDescription
            setSpacesOutput(renderSpacesOutput(command: command, output: "Error: \(message)"))
            setStatus(message, isError: true)
        }
    }

    func refreshSpacesScreenPopup() {
        guard spacesScreenPopup != nil else {
            return
        }

        spacesScreenPopup.removeAllItems()
        for (index, screen) in NSScreen.screens.enumerated() {
            let name = screen.localizedName.isEmpty ? "Display \(index + 1)" : screen.localizedName
            let displayID = screenCGDisplayID(screen)
            let uuid = displayID.flatMap { displayUUIDString(for: $0) } ?? "unknown"
            spacesScreenPopup.addItem(withTitle: "\(name) (\(uuid))")
            spacesScreenPopup.lastItem?.representedObject = displayID.map { NSNumber(value: $0) }
        }
        spacesScreenPopup.isEnabled = spacesScreenPopup.numberOfItems > 0
    }

    func runSpacesCommand(_ command: SpacesCommand) throws -> String {
        switch command {
        case .refresh:
            refreshSpacesScreenPopup()
            return try formattedSpacesOverview(includeMissionControlNames: false)
        case .screensHaveSeparateSpaces:
            return "screensHaveSeparateSpaces = \(spacesAPI.screensHaveSeparateSpaces())"
        case .dataManagedDisplaySpaces:
            return try jsonString(spacesAPI.dataManagedDisplaySpaces())
        case .dataMissionControlAXUIElementData:
            return try describeAXNode(spacesAPI.dataMissionControlAXUIElementData(closeAfterCapture: shouldCloseMissionControlAfterCommand()))
        case .focusedSpace:
            return "focusedSpace = \(try spacesAPI.focusedSpace())"
        case .spacesForScreen:
            return try formattedSelectedScreenSpaces()
        case .activeSpaceOnScreen:
            return "activeSpaceOnScreen = \(try spacesAPI.activeSpaceOnScreen(selectedSpaceScreenSpecifier()))"
        case .activeSpaces:
            return try formattedActiveSpaces()
        case .allSpaces:
            return try formattedSpacesOverview(includeMissionControlNames: true)
        case .spaceDisplay:
            return "spaceDisplay = \(try spacesAPI.spaceDisplay(requiredSpaceID()))"
        case .spaceType:
            return "spaceType = \(try spacesAPI.spaceType(requiredSpaceID()).displayName)"
        case .windowsForSpace:
            return "windowsForSpace = \(try spacesAPI.windowsForSpace(requiredSpaceID()))"
        case .windowSpaces:
            return "windowSpaces = \(try spacesAPI.windowSpaces(requiredWindowID()))"
        case .moveWindowToSpace:
            let windowID = try requiredWindowID()
            let spaceID = try requiredSpaceID()
            let force = spacesForceMoveCheckbox.state == .on
            let beforeSpaceIDs = try? spacesAPI.windowSpaces(windowID)
            try spacesAPI.moveWindowToSpace(
                windowID: windowID,
                spaceID: spaceID,
                force: force
            )
            let afterSpaceIDs = waitForWindow(windowID, toReach: spaceID, timeout: 0.75)
                ?? (try? spacesAPI.windowSpaces(windowID))
            return """
            windowID = \(windowID)
            targetSpaceID = \(spaceID)
            force = \(force)
            beforeWindowSpaces = \(formatSpaceIDs(beforeSpaceIDs))
            afterWindowSpaces = \(formatSpaceIDs(afterSpaceIDs))
            verified = \(afterSpaceIDs?.contains(spaceID) == true)
            """
        case .placementLog:
            return PlacementDiagnostics.contents()
        case .toggleShowDesktop:
            try spacesAPI.toggleShowDesktop()
            return "Toggled Show Desktop."
        case .toggleMissionControl:
            try spacesAPI.toggleMissionControl()
            return "Toggled Mission Control."
        case .openMissionControl:
            try spacesAPI.openMissionControl()
            return "Opened Mission Control."
        case .closeMissionControl:
            try spacesAPI.closeMissionControl()
            return "Closed Mission Control."
        case .toggleAppExpose:
            try spacesAPI.toggleAppExpose()
            return "Toggled App Expose."
        case .toggleLaunchPad:
            try spacesAPI.toggleLaunchPad()
            return "Toggled Launchpad."
        case .missionControlSpaceNames:
            return try formattedSpaceNames(spacesAPI.missionControlSpaceNames(closeMissionControl: shouldCloseMissionControlAfterCommand()))
        case .addSpaceToScreen:
            try spacesAPI.addSpaceToScreen(selectedSpaceScreenSpecifier(), closeMissionControl: shouldCloseMissionControlAfterCommand())
            return "Added a space to the selected screen."
        case .gotoSpace:
            try spacesAPI.gotoSpace(requiredSpaceID())
            return "Switched to space \(try requiredSpaceID())."
        case .removeSpace:
            try spacesAPI.removeSpace(requiredSpaceID(), closeMissionControl: shouldCloseMissionControlAfterCommand())
            return "Removed space \(try requiredSpaceID())."
        case .saveMissionControlWaitTime:
            saveMissionControlWaitTime()
            return "Saved Mission Control wait time: \(spacesAPI.missionControlWaitTime)s."
        case .startWatcher:
            startSpacesWatcher()
            return "Started spaces watcher."
        case .stopWatcher:
            stopSpacesWatcher()
            return "Stopped spaces watcher."
        }
    }

    func commandRows() -> [[NSView]] {
        let rows: [[SpacesCommand]] = [
            [.refresh, .screensHaveSeparateSpaces, .focusedSpace, .dataManagedDisplaySpaces],
            [.allSpaces, .activeSpaces, .spacesForScreen, .activeSpaceOnScreen],
            [.spaceDisplay, .spaceType, .windowsForSpace, .windowSpaces],
            [.moveWindowToSpace, .placementLog, .addSpaceToScreen, .gotoSpace],
            [.removeSpace, .toggleMissionControl, .openMissionControl, .closeMissionControl],
            [.missionControlSpaceNames, .toggleShowDesktop, .toggleAppExpose, .toggleLaunchPad],
            [.dataMissionControlAXUIElementData, .saveMissionControlWaitTime, .startWatcher, .stopWatcher]
        ]

        return rows.map { row in
            row.map { command in
                let button = NSButton(title: command.title, target: self, action: #selector(performSpacesCommand(_:)))
                button.bezelStyle = .rounded
                button.identifier = NSUserInterfaceItemIdentifier(command.rawValue)
                button.toolTip = tooltip(for: command)
                button.widthAnchor.constraint(equalToConstant: 190).isActive = true
                return button
            }
        }
    }

    func tooltip(for command: SpacesCommand) -> String {
        switch command {
        case .refresh:
            return "Refresh screen choices and print a short spaces summary."
        case .screensHaveSeparateSpaces:
            return "Report whether macOS gives each display its own set of spaces."
        case .dataManagedDisplaySpaces:
            return "Print raw SLSCopyManagedDisplaySpaces data."
        case .dataMissionControlAXUIElementData:
            return "Open Mission Control and print the relevant Dock Accessibility tree."
        case .focusedSpace:
            return "Print the currently focused space ID."
        case .spacesForScreen:
            return "Print all spaces for the selected screen."
        case .activeSpaceOnScreen:
            return "Print the active space on the selected screen."
        case .activeSpaces:
            return "Print active spaces for all screens."
        case .allSpaces:
            return "Print every known space grouped by display UUID."
        case .spaceDisplay:
            return "Find which display owns the Space ID field."
        case .spaceType:
            return "Print whether the Space ID field is a user or fullscreen space."
        case .windowsForSpace:
            return "Print window IDs in the Space ID field."
        case .windowSpaces:
            return "Print spaces containing the Window ID field."
        case .moveWindowToSpace:
            return "Move the Window ID field to the Space ID field."
        case .placementLog:
            return "Print the SpaceSets app switcher window placement diagnostic log."
        case .toggleShowDesktop:
            return "Ask Dock to toggle Show Desktop."
        case .toggleMissionControl:
            return "Ask Dock to toggle Mission Control."
        case .openMissionControl:
            return "Open Mission Control if it is closed."
        case .closeMissionControl:
            return "Close Mission Control if it is open."
        case .toggleAppExpose:
            return "Ask Dock to toggle App Expose."
        case .toggleLaunchPad:
            return "Ask Dock to toggle Launchpad."
        case .missionControlSpaceNames:
            return "Read Mission Control Accessibility labels for spaces."
        case .addSpaceToScreen:
            return "Add a new space to the selected screen through Mission Control."
        case .gotoSpace:
            return "Switch to the Space ID field through Mission Control."
        case .removeSpace:
            return "Remove the Space ID field through Mission Control."
        case .saveMissionControlWaitTime:
            return "Save the Mission Control wait time to SpaceSets settings."
        case .startWatcher:
            return "Start watching active space changes and print active Space IDs."
        case .stopWatcher:
            return "Stop watching active space changes."
        }
    }

    func spacesSummary() throws -> String {
        try formattedSpacesOverview(includeMissionControlNames: false)
    }

    func selectedSpaceScreenSpecifier() throws -> SpaceScreenSpecifier {
        guard let item = spacesScreenPopup.selectedItem,
              let number = item.representedObject as? NSNumber else {
            throw HammerspoonSpacesError.invalidScreen("selected")
        }
        return .displayID(CGDirectDisplayID(number.uint32Value))
    }

    func requiredSpaceID() throws -> SpaceID {
        let trimmed = spacesSpaceIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = SpaceID(trimmed) else {
            throw SpaceSetsError.message("Enter a valid Space ID first.")
        }
        return value
    }

    func requiredWindowID() throws -> WindowID {
        let trimmed = spacesWindowIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = WindowID(trimmed) else {
            throw SpaceSetsError.message("Enter a valid Window ID first.")
        }
        return value
    }

    func shouldCloseMissionControlAfterCommand() -> Bool {
        spacesCloseMissionControlCheckbox.state == .on
    }

    func applyMissionControlWaitTime() {
        let trimmed = spacesWaitTimeField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = TimeInterval(trimmed), value >= 0 {
            spacesAPI.missionControlWaitTime = value
        }
    }

    func saveMissionControlWaitTime() {
        applyMissionControlWaitTime()
        settings.spacesMissionControlWaitTime = spacesAPI.missionControlWaitTime
        store.save(settings)
    }

    func startSpacesWatcher() {
        guard spacesWatcherObserver == nil else {
            return
        }

        let center = NSWorkspace.shared.notificationCenter
        spacesWatcherObserver = center.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.recordSpacesWatcherEvent()
        }
        recordSpacesWatcherEvent(prefix: "started")
    }

    func stopSpacesWatcher() {
        if let spacesWatcherObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spacesWatcherObserver)
            self.spacesWatcherObserver = nil
        }
    }

    func recordSpacesWatcherEvent(prefix: String = "changed") {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let focusedSpace: String
        do {
            focusedSpace = String(try spacesAPI.focusedSpace())
        } catch {
            focusedSpace = "error: \(error.localizedDescription)"
        }

        spacesWatcherEvents.insert("[\(timestamp)] \(prefix): focusedSpace=\(focusedSpace)", at: 0)
        spacesWatcherEvents = Array(spacesWatcherEvents.prefix(20))
        setSpacesOutput(spacesWatcherEvents.joined(separator: "\n"))
    }

    func setSpacesOutput(_ output: String) {
        guard spacesOutputView != nil else {
            return
        }
        spacesOutputView.string = output
        spacesOutputView.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    @objc func copySpacesOutput(_ sender: Any?) {
        let output = spacesOutputView?.string ?? ""
        guard !output.isEmpty else {
            setStatus("No Spaces API output to copy.", isError: true)
            return
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(output, forType: .string)
        setStatus("Copied Spaces API output.")
    }

    func renderSpacesOutput(command: SpacesCommand, output: String) -> String {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        return "\(command.title)  \(timestamp)\n\n\(output)"
    }

    func formattedSpacesOverview(includeMissionControlNames: Bool) throws -> String {
        let displays = try spacesAPI.managedDisplaySpaces()
        let names = includeMissionControlNames
            ? (try? spacesAPI.missionControlSpaceNames(closeMissionControl: shouldCloseMissionControlAfterCommand()))
            : nil
        let focusedSpace = try? spacesAPI.focusedSpace()

        var lines: [String] = []
        lines.append("screensHaveSeparateSpaces = \(spacesAPI.screensHaveSeparateSpaces())")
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
        let spaces = try spacesAPI.spacesForScreen(selectedSpaceScreenSpecifier())
        let displayTitle = spacesScreenPopup.selectedItem?.title ?? "Selected Screen"
        var lines = ["\(displayTitle)"]
        for (index, spaceID) in spaces.enumerated() {
            let kind = (try? spacesAPI.spaceType(spaceID).displayName) ?? "unknown"
            lines.append("  Space \(index + 1): id=\(spaceID), type=\(kind)")
        }
        return lines.joined(separator: "\n")
    }

    func formattedActiveSpaces() throws -> String {
        let activeSpaces = try spacesAPI.activeSpaces()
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
            let name = screen.localizedName.isEmpty ? "Main Display" : screen.localizedName
            return "\(name) [Main]"
        }

        if let screen = NSScreen.screens.first(where: { screen in
            guard let displayID = screenCGDisplayID(screen),
                  let uuid = displayUUIDString(for: displayID) else {
                return false
            }
            return uuid == identifier
        }) {
            let name = screen.localizedName.isEmpty ? "Display" : screen.localizedName
            return "\(name) [\(identifier)]"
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
