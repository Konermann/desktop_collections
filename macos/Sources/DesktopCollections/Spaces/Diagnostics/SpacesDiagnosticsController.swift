import AppKit
import CoreGraphics
import Foundation

final class SpacesDiagnosticsController: NSObject {
    private unowned let app: AppCoordinator
    private var commandButtons: [SpacesCommand: NSButton] = [:]
    private let capabilityState: SpacesDiagnosticsCapabilityState

    init(app: AppCoordinator) {
        self.app = app
        capabilityState = SpacesDiagnosticsCapabilityState(app: app)
    }
    func makeSpacesTab() -> NSView {
        commandButtons.removeAll()
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("Diagnostics"))
        addSettingsGroup(
            title: "Log",
            description: "Read it before you share it. It can contain the names of apps and collections.",
            to: stack,
            content: app.systemController.addLogSettings
        )
        stack.addArrangedSubview(sectionTitle("Spaces"))

        app.settingsUI.spacesScreenPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        app.settingsUI.spacesScreenPopup.widthAnchor.constraint(equalToConstant: 520).isActive = true
        app.settingsUI.spacesScreenPopup.toolTip = "Screen used by screen-specific space commands."

        app.settingsUI.spacesSpaceIDField = NSTextField(string: "")
        app.settingsUI.spacesSpaceIDField.placeholderString = "Space ID"
        app.settingsUI.spacesSpaceIDField.widthAnchor.constraint(equalToConstant: 520).isActive = true
        app.settingsUI.spacesSpaceIDField.toolTip = "Space ID for space-specific commands like Go To Space, Remove Space, Space Type, or Windows For Space."

        app.settingsUI.spacesWindowIDField = NSComboBox()
        app.settingsUI.spacesWindowIDField.placeholderString = "Window ID or choose an app window"
        app.settingsUI.spacesWindowIDField.widthAnchor.constraint(equalToConstant: 520).isActive = true
        app.settingsUI.spacesWindowIDField.numberOfVisibleItems = 14
        app.settingsUI.spacesWindowIDField.completes = true
        app.settingsUI.spacesWindowIDField.toolTip = "Choose a human-readable app window or enter a raw Window ID."

        let targetGrid = NSGridView(views: [
            [formLabel("Display"), app.settingsUI.spacesScreenPopup],
            [formLabel("Space"), app.settingsUI.spacesSpaceIDField],
            [formLabel("Window"), app.settingsUI.spacesWindowIDField]
        ])
        targetGrid.rowSpacing = 8
        targetGrid.columnSpacing = 8
        stack.addArrangedSubview(targetGrid)

        app.settingsUI.spacesForceMoveCheckbox = settingsSwitch()

        app.settingsUI.spacesCloseMissionControlCheckbox = settingsSwitch()
        app.settingsUI.spacesCloseMissionControlCheckbox.state = .on

        app.settingsUI.spacesWaitTimeField = NSTextField(string: String(format: "%.2f", app.spacesAPI.missionControlWaitTime))
        app.settingsUI.spacesWaitTimeField.widthAnchor.constraint(equalToConstant: 64).isActive = true
        app.settingsUI.spacesWaitTimeField.toolTip = "Seconds to wait after opening Mission Control before Accessibility commands inspect it."

        let optionsRow = horizontalRow()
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

        let legend = SpacesDiagnosticsCommandViewFactory.makeCapabilityLegend()
        stack.addArrangedSubview(legend)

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
        scrollView.hasHorizontalScroller = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.heightAnchor.constraint(equalToConstant: 260).isActive = true
        stack.addArrangedSubview(scrollView)
        scrollView.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        app.settingsUI.spacesOutputView = scrollView.documentView as? NSTextView ?? NSTextView()
        app.settingsUI.spacesOutputView.isEditable = false
        app.settingsUI.spacesOutputView.isSelectable = true
        app.settingsUI.spacesOutputView.isHorizontallyResizable = false
        app.settingsUI.spacesOutputView.isVerticallyResizable = true
        app.settingsUI.spacesOutputView.autoresizingMask = [.width]
        app.settingsUI.spacesOutputView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        app.settingsUI.spacesOutputView.textContainerInset = NSSize(width: 8, height: 8)
        app.settingsUI.spacesOutputView.textContainer?.containerSize = NSSize(
            width: max(scrollView.contentSize.width, 1),
            height: CGFloat.greatestFiniteMagnitude
        )
        app.settingsUI.spacesOutputView.textContainer?.widthTracksTextView = true

        let commandControls = SpacesDiagnosticsCommandViewFactory.makeCommandSections(
            target: self,
            action: #selector(performSpacesCommand(_:))
        )
        commandButtons = commandControls.buttons
        stack.addArrangedSubview(commandControls.view)
        commandControls.view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        refreshSpacesScreenPopup()
        refreshSpacesWindowChoices()
        refreshCommandButtonStates()
        setSpacesOutput("Ready. Choose a command below.\n\n\(capabilityState.summary())")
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
        let started = CFAbsoluteTimeGetCurrent()
        do {
            applyMissionControlWaitTime()
            let output = try runSpacesCommand(command)
            capabilityState.clearRuntimeFailure(for: command)
            refreshCommandButtonStates()
            setSpacesOutput(renderSpacesOutput(command: command, output: output))
            app.setStatus("\(command.title) output updated.")
            let duration = Int((CFAbsoluteTimeGetCurrent() - started) * 1_000)
            desktopCollectionsDebugLog(
                "command=\(command.rawValue) result=success duration_ms=\(duration)",
                category: "SpacesAPI"
            )
        } catch {
            let message = error.localizedDescription
            capabilityState.recordFailure(command: command, error: error)
            refreshCommandButtonStates()
            setSpacesOutput(renderSpacesOutput(command: command, output: "Error: \(message)"))
            app.setStatus(message, isError: true)
            let duration = Int((CFAbsoluteTimeGetCurrent() - started) * 1_000)
            desktopCollectionsDebugLog(
                "command=\(command.rawValue) result=failure duration_ms=\(duration) error=\(message)",
                category: "SpacesAPI"
            )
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
            app.settingsUI.spacesScreenPopup.addItem(
                withTitle: app.workspaceNaming.monitorLabel(
                    forDisplayAt: index,
                    includeSystemNameForCustom: true
                )
            )
            app.settingsUI.spacesScreenPopup.lastItem?.representedObject = displayID.map { NSNumber(value: $0) }
            app.settingsUI.spacesScreenPopup.lastItem?.toolTip = "\(name) (\(uuid))"
        }
        app.settingsUI.spacesScreenPopup.isEnabled = app.settingsUI.spacesScreenPopup.numberOfItems > 0
    }

    func refreshSpacesWindowChoices() {
        guard app.settingsUI.spacesWindowIDField != nil else {
            return
        }
        let currentValue = app.settingsUI.spacesWindowIDField.stringValue
        let windows = app.spacesWindowMetadataResolver.allWindows()
            .filter(\.isApplicationWindow)
            .sorted {
                let appComparison = $0.applicationName.localizedStandardCompare($1.applicationName)
                if appComparison != .orderedSame {
                    return appComparison == .orderedAscending
                }
                return ($0.title ?? "").localizedStandardCompare($1.title ?? "") == .orderedAscending
            }
        app.settingsUI.spacesWindowIDField.removeAllItems()
        app.settingsUI.spacesWindowIDField.addItems(withObjectValues: windows.map(\.selectionTitle))
        app.settingsUI.spacesWindowIDField.stringValue = currentValue
    }

    func refreshCommandButtonStates() {
        for (command, button) in commandButtons {
            SpacesDiagnosticsCommandViewFactory.configure(
                button,
                command: command,
                capability: capabilityState.capability(for: command)
            )
        }
    }

    func runSpacesCommand(_ command: SpacesCommand) throws -> String {
        switch command {
        case .refresh:
            refreshSpacesScreenPopup()
            refreshSpacesWindowChoices()
            refreshCommandButtonStates()
            return try app.spacesOutputFormatter.formattedSpacesOverview(includeMissionControlNames: false) +
                "\n\n" + capabilityState.summary()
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
            return try app.spacesOutputFormatter.formattedWindowsForSpace(requiredSpaceID())
        case .windowSpaces:
            return try app.spacesOutputFormatter.formattedWindowSpaces(requiredWindowID())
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
            Window
            \(app.spacesOutputFormatter.formattedWindowSummary(windowID))

            Target
              Space ID \(spaceID)
              Force: \(force)

            Before
              \(app.spacesOutputFormatter.formattedSpaceIDs(beforeSpaceIDs))

            After
              \(app.spacesOutputFormatter.formattedSpaceIDs(afterSpaceIDs))

            Verified: \(afterSpaceIDs?.contains(spaceID) == true)
            """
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
            throw DesktopCollectionsError.message("Enter a valid Space ID first.")
        }
        return value
    }

    func requiredWindowID() throws -> WindowID {
        let trimmed = app.settingsUI.spacesWindowIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let leadingDigits = trimmed.prefix(while: { $0.isNumber })
        guard !leadingDigits.isEmpty,
              let value = WindowID(leadingDigits) else {
            throw DesktopCollectionsError.message("Enter a valid Window ID first.")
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
        let capability = capabilityState.capability(for: command)
        return "\(command.title)  \(timestamp)\nStatus: \(capability.reliability.title)\n\(capability.detail)\n\n\(output)"
    }

}
