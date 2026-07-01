import AppKit
import CoreGraphics
import Foundation

final class SpacesDiagnosticsController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }
    func makeSpacesTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("Hammerspoon Spaces API"))

        let optionsRow = horizontalRow()
        app.settingsUI.spacesScreenPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        app.settingsUI.spacesScreenPopup.widthAnchor.constraint(equalToConstant: 260).isActive = true
        app.settingsUI.spacesScreenPopup.toolTip = "Screen used by screen-specific space commands."

        app.settingsUI.spacesSpaceIDField = NSTextField(string: "")
        app.settingsUI.spacesSpaceIDField.placeholderString = "Space ID"
        app.settingsUI.spacesSpaceIDField.widthAnchor.constraint(equalToConstant: 120).isActive = true
        app.settingsUI.spacesSpaceIDField.toolTip = "Space ID for space-specific commands like Go To Space, Remove Space, Space Type, or Windows For Space."

        app.settingsUI.spacesWindowIDField = NSTextField(string: "")
        app.settingsUI.spacesWindowIDField.placeholderString = "Window ID"
        app.settingsUI.spacesWindowIDField.widthAnchor.constraint(equalToConstant: 120).isActive = true
        app.settingsUI.spacesWindowIDField.toolTip = "Window ID for window-specific commands like Window Spaces or Move Window To Space."

        app.settingsUI.spacesForceMoveCheckbox = settingsSwitch()

        app.settingsUI.spacesCloseMissionControlCheckbox = settingsSwitch()
        app.settingsUI.spacesCloseMissionControlCheckbox.state = .on

        app.settingsUI.spacesWaitTimeField = NSTextField(string: String(format: "%.2f", app.spacesAPI.missionControlWaitTime))
        app.settingsUI.spacesWaitTimeField.widthAnchor.constraint(equalToConstant: 64).isActive = true
        app.settingsUI.spacesWaitTimeField.toolTip = "Seconds to wait after opening Mission Control before Accessibility commands inspect it."

        optionsRow.addArrangedSubview(app.settingsUI.spacesScreenPopup)
        optionsRow.addArrangedSubview(app.settingsUI.spacesSpaceIDField)
        optionsRow.addArrangedSubview(app.settingsUI.spacesWindowIDField)
        optionsRow.addArrangedSubview(switchRow(
            "Force",
            switchControl: app.settingsUI.spacesForceMoveCheckbox,
            toolTip: "Allow moving windows even when the source or target space is not a normal user space."
        ))
        optionsRow.addArrangedSubview(switchRow(
            "Close MC",
            switchControl: app.settingsUI.spacesCloseMissionControlCheckbox,
            toolTip: "Close Mission Control after commands that need it."
        ))
        optionsRow.addArrangedSubview(formLabel("MC Wait"))
        optionsRow.addArrangedSubview(app.settingsUI.spacesWaitTimeField)
        stack.addArrangedSubview(optionsRow)

        let outputHeaderRow = horizontalRow()
        outputHeaderRow.addArrangedSubview(sectionTitle("Output"))

        let outputHeaderSpacer = NSView()
        outputHeaderSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        outputHeaderRow.addArrangedSubview(outputHeaderSpacer)

        app.settingsUI.spacesCopyOutputButton = NSButton(title: "Copy Output", target: self, action: #selector(copySpacesOutput(_:)))
        app.settingsUI.spacesCopyOutputButton.bezelStyle = .rounded
        app.settingsUI.spacesCopyOutputButton.toolTip = "Copy the current Spaces API output to the clipboard."
        outputHeaderRow.addArrangedSubview(app.settingsUI.spacesCopyOutputButton)
        stack.addArrangedSubview(outputHeaderRow)

        let scrollView = NSTextView.scrollableTextView()
        scrollView.borderType = .bezelBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.widthAnchor.constraint(equalToConstant: 900).isActive = true
        scrollView.heightAnchor.constraint(equalToConstant: 260).isActive = true

        app.settingsUI.spacesOutputView = scrollView.documentView as? NSTextView ?? NSTextView()
        app.settingsUI.spacesOutputView.isEditable = false
        app.settingsUI.spacesOutputView.isSelectable = true
        app.settingsUI.spacesOutputView.isHorizontallyResizable = true
        app.settingsUI.spacesOutputView.isVerticallyResizable = true
        app.settingsUI.spacesOutputView.autoresizingMask = [.width]
        app.settingsUI.spacesOutputView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        app.settingsUI.spacesOutputView.textContainerInset = NSSize(width: 8, height: 8)
        app.settingsUI.spacesOutputView.textContainer?.containerSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        app.settingsUI.spacesOutputView.textContainer?.widthTracksTextView = false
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
            app.setStatus("\(command.title) output updated.")
        } catch {
            let message = error.localizedDescription
            setSpacesOutput(renderSpacesOutput(command: command, output: "Error: \(message)"))
            app.setStatus(message, isError: true)
        }
    }

    func refreshSpacesScreenPopup() {
        guard app.settingsUI.spacesScreenPopup != nil else {
            return
        }

        app.settingsUI.spacesScreenPopup.removeAllItems()
        for (index, screen) in NSScreen.screens.enumerated() {
            let name = screen.localizedName.isEmpty ? "Display \(index + 1)" : screen.localizedName
            let displayID = SpaceService.screenCGDisplayID(screen)
            let uuid = displayID.flatMap { SpaceService.displayUUIDString(for: $0) } ?? "unknown"
            app.settingsUI.spacesScreenPopup.addItem(withTitle: monitorLabel(forDisplayAt: index))
            app.settingsUI.spacesScreenPopup.lastItem?.representedObject = displayID.map { NSNumber(value: $0) }
            app.settingsUI.spacesScreenPopup.lastItem?.toolTip = "\(name) (\(uuid))"
        }
        app.settingsUI.spacesScreenPopup.isEnabled = app.settingsUI.spacesScreenPopup.numberOfItems > 0
    }

    func runSpacesCommand(_ command: SpacesCommand) throws -> String {
        switch command {
        case .refresh:
            refreshSpacesScreenPopup()
            return try app.spacesOutputFormatter.formattedSpacesOverview(includeMissionControlNames: false)
        case .screensHaveSeparateSpaces:
            return "screensHaveSeparateSpaces = \(app.spacesAPI.screensHaveSeparateSpaces())"
        case .dataManagedDisplaySpaces:
            return try app.spacesOutputFormatter.jsonString(app.spacesAPI.dataManagedDisplaySpaces())
        case .dataMissionControlAXUIElementData:
            return try app.spacesOutputFormatter.describeAXNode(app.spacesAPI.dataMissionControlAXUIElementData(closeAfterCapture: shouldCloseMissionControlAfterCommand()))
        case .focusedSpace:
            return "focusedSpace = \(try app.spacesAPI.focusedSpace())"
        case .spacesForScreen:
            return try app.spacesOutputFormatter.formattedSelectedScreenSpaces()
        case .activeSpaceOnScreen:
            return "activeSpaceOnScreen = \(try app.spacesAPI.activeSpaceOnScreen(selectedSpaceScreenSpecifier()))"
        case .activeSpaces:
            return try app.spacesOutputFormatter.formattedActiveSpaces()
        case .allSpaces:
            return try app.spacesOutputFormatter.formattedSpacesOverview(includeMissionControlNames: true)
        case .spaceDisplay:
            return "spaceDisplay = \(try app.spacesAPI.spaceDisplay(requiredSpaceID()))"
        case .spaceType:
            return "spaceType = \(try app.spacesAPI.spaceType(requiredSpaceID()).displayName)"
        case .windowsForSpace:
            return "windowsForSpace = \(try app.spacesAPI.windowsForSpace(requiredSpaceID()))"
        case .windowSpaces:
            return "windowSpaces = \(try app.spacesAPI.windowSpaces(requiredWindowID()))"
        case .moveWindowToSpace:
            let windowID = try requiredWindowID()
            let spaceID = try requiredSpaceID()
            let force = app.settingsUI.spacesForceMoveCheckbox.state == .on
            let beforeSpaceIDs = try? app.spacesAPI.windowSpaces(windowID)
            try app.spacesAPI.moveWindowToSpace(
                windowID: windowID,
                spaceID: spaceID,
                force: force
            )
            let afterSpaceIDs = app.switcherCoordinator.placementService.waitForWindow(
                windowID,
                toReach: spaceID,
                spacesAPI: app.spacesAPI,
                timeout: 0.75
            )
                ?? (try? app.spacesAPI.windowSpaces(windowID))
            return """
            windowID = \(windowID)
            targetSpaceID = \(spaceID)
            force = \(force)
            beforeWindowSpaces = \(app.switcherCoordinator.placementService.formatSpaceIDs(beforeSpaceIDs))
            afterWindowSpaces = \(app.switcherCoordinator.placementService.formatSpaceIDs(afterSpaceIDs))
            verified = \(afterSpaceIDs?.contains(spaceID) == true)
            """
        case .placementLog:
            return PlacementDiagnostics.contents()
        case .toggleShowDesktop:
            try app.spacesAPI.toggleShowDesktop()
            return "Toggled Show Desktop."
        case .toggleMissionControl:
            try app.spacesAPI.toggleMissionControl()
            return "Toggled Mission Control."
        case .openMissionControl:
            try app.spacesAPI.openMissionControl()
            return "Opened Mission Control."
        case .closeMissionControl:
            try app.spacesAPI.closeMissionControl()
            return "Closed Mission Control."
        case .toggleAppExpose:
            try app.spacesAPI.toggleAppExpose()
            return "Toggled App Expose."
        case .toggleLaunchPad:
            try app.spacesAPI.toggleLaunchPad()
            return "Toggled Launchpad."
        case .missionControlSpaceNames:
            return try app.spacesOutputFormatter.formattedSpaceNames(app.spacesAPI.missionControlSpaceNames(closeMissionControl: shouldCloseMissionControlAfterCommand()))
        case .addSpaceToScreen:
            try app.spacesAPI.addSpaceToScreen(selectedSpaceScreenSpecifier(), closeMissionControl: shouldCloseMissionControlAfterCommand())
            return "Added a space to the selected screen."
        case .gotoSpace:
            try app.spacesAPI.gotoSpace(requiredSpaceID())
            return "Switched to space \(try requiredSpaceID())."
        case .removeSpace:
            try app.spacesAPI.removeSpace(requiredSpaceID(), closeMissionControl: shouldCloseMissionControlAfterCommand())
            return "Removed space \(try requiredSpaceID())."
        case .saveMissionControlWaitTime:
            saveMissionControlWaitTime()
            return "Saved Mission Control wait time: \(app.spacesAPI.missionControlWaitTime)s."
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
        try app.spacesOutputFormatter.formattedSpacesOverview(includeMissionControlNames: false)
    }

    func selectedSpaceScreenSpecifier() throws -> SpaceScreenSpecifier {
        guard let item = app.settingsUI.spacesScreenPopup.selectedItem,
              let number = item.representedObject as? NSNumber else {
            throw HammerspoonSpacesError.invalidScreen("selected")
        }
        return .displayID(CGDirectDisplayID(number.uint32Value))
    }

    func requiredSpaceID() throws -> SpaceID {
        let trimmed = app.settingsUI.spacesSpaceIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = SpaceID(trimmed) else {
            throw SpaceSetsError.message("Enter a valid Space ID first.")
        }
        return value
    }

    func requiredWindowID() throws -> WindowID {
        let trimmed = app.settingsUI.spacesWindowIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = WindowID(trimmed) else {
            throw SpaceSetsError.message("Enter a valid Window ID first.")
        }
        return value
    }

    func shouldCloseMissionControlAfterCommand() -> Bool {
        app.settingsUI.spacesCloseMissionControlCheckbox.state == .on
    }

    func applyMissionControlWaitTime() {
        let trimmed = app.settingsUI.spacesWaitTimeField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = TimeInterval(trimmed), value >= 0 {
            app.spacesAPI.missionControlWaitTime = value
        }
    }

    func saveMissionControlWaitTime() {
        applyMissionControlWaitTime()
        app.settingsService.setSpacesMissionControlWaitTime(app.spacesAPI.missionControlWaitTime)
        app.saveSettings()
    }

    func startSpacesWatcher() {
        guard app.settingsUI.spacesWatcherObserver == nil else {
            return
        }

        let center = NSWorkspace.shared.notificationCenter
        app.settingsUI.spacesWatcherObserver = center.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.recordSpacesWatcherEvent()
        }
        recordSpacesWatcherEvent(prefix: "started")
    }

    func stopSpacesWatcher() {
        if let spacesWatcherObserver = app.settingsUI.spacesWatcherObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spacesWatcherObserver)
            self.app.settingsUI.spacesWatcherObserver = nil
        }
    }

    func recordSpacesWatcherEvent(prefix: String = "changed") {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let focusedSpace: String
        do {
            focusedSpace = String(try app.spacesAPI.focusedSpace())
        } catch {
            focusedSpace = "error: \(error.localizedDescription)"
        }

        app.settingsUI.spacesWatcherEvents.insert("[\(timestamp)] \(prefix): focusedSpace=\(focusedSpace)", at: 0)
        app.settingsUI.spacesWatcherEvents = Array(app.settingsUI.spacesWatcherEvents.prefix(20))
        setSpacesOutput(app.settingsUI.spacesWatcherEvents.joined(separator: "\n"))
    }

    func setSpacesOutput(_ output: String) {
        guard app.settingsUI.spacesOutputView != nil else {
            return
        }
        app.settingsUI.spacesOutputView.string = output
        app.settingsUI.spacesOutputView.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    @objc func copySpacesOutput(_ sender: Any?) {
        let output = app.settingsUI.spacesOutputView?.string ?? ""
        guard !output.isEmpty else {
            app.setStatus("No Spaces API output to copy.", isError: true)
            return
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(output, forType: .string)
        app.setStatus("Copied Spaces API output.")
    }

    func renderSpacesOutput(command: SpacesCommand, output: String) -> String {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        return "\(command.title)  \(timestamp)\n\n\(output)"
    }

}
