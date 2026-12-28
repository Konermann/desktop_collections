import CoreGraphics
import SwiftUI

/// Runs the commands of the page "Diagnostics" and shows what macOS answers.
final class SpacesDiagnosticsController: ObservableObject {
    struct Display: Identifiable {
        let id: CGDirectDisplayID
        let name: String
    }

    struct Window: Identifiable {
        let id: WindowID
        let title: String
    }

    private unowned let app: AppCoordinator
    private let capabilityState: SpacesDiagnosticsCapabilityState
    private var watcher: NSObjectProtocol?
    private var watcherEvents: [String] = []

    // What the commands work with.
    @Published var displayID: CGDirectDisplayID?
    @Published var spaceID = ""
    @Published var windowID = ""
    @Published var forcesMove = false
    @Published var closesMissionControl = true
    @Published var waitTime = ""

    @Published private(set) var displays: [Display] = []
    @Published private(set) var windows: [Window] = []
    @Published private(set) var capabilities: [SpacesCommand: SpacesCommandCapability] = [:]
    @Published private(set) var output = ""

    init(app: AppCoordinator) {
        self.app = app
        capabilityState = SpacesDiagnosticsCapabilityState(app: app)
    }

    func refresh() {
        refreshDisplays()
        refreshWindows()
        refreshCapabilities()
        if waitTime.isEmpty {
            waitTime = String(format: "%.2f", app.spacesAPI.missionControlWaitTime)
        }
        if output.isEmpty {
            output = capabilityState.summary()
        }
    }

    private func refreshDisplays() {
        displays = NSScreen.screens.enumerated().compactMap { index, screen in
            SpaceService.screenCGDisplayID(screen).map { id in
                Display(
                    id: id,
                    name: app.workspaceNaming.monitorLabel(forDisplayAt: index, includeSystemNameForCustom: true)
                )
            }
        }
        if !displays.contains(where: { $0.id == displayID }) {
            displayID = displays.first?.id
        }
    }

    private func refreshWindows() {
        windows = app.spacesWindowMetadataResolver.allWindows()
            .filter(\.isApplicationWindow)
            .map { Window(id: $0.id, title: $0.selectionTitle) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func refreshCapabilities() {
        capabilities = Dictionary(uniqueKeysWithValues: SpacesCommand.allCases.map {
            ($0, capabilityState.capability(for: $0))
        })
    }

    // MARK: Commands

    /// Asks before a command that nobody can undo.
    func choose(_ command: SpacesCommand) {
        guard command.isIrreversible else {
            run(command)
            return
        }
        let question = Question(
            title: "Remove this space?",
            losses: ["Space \(spaceID). The windows on it move to another one."],
            keeps: ["All other spaces and all windows"],
            answers: ["Remove Space"]
        )
        question.ask(on: app.window) { [weak self] _ in
            self?.run(command)
        }
    }

    private func run(_ command: SpacesCommand) {
        let started = CFAbsoluteTimeGetCurrent()
        let result: String
        do {
            applyMissionControlWaitTime()
            let output = try output(of: command)
            capabilityState.clearRuntimeFailure(for: command)
            show(output, of: command)
            app.setStatus("\(command.title): done.")
            result = "success"
        } catch {
            let message = error.localizedDescription
            capabilityState.recordFailure(command: command, error: error)
            show("Error: \(message)", of: command)
            app.setStatus(message, isError: true)
            result = "failure error=\(message)"
        }
        refreshCapabilities()
        let duration = Int((CFAbsoluteTimeGetCurrent() - started) * 1_000)
        desktopCollectionsDebugLog(
            "command=\(command.rawValue) duration_ms=\(duration) result=\(result)",
            category: "SpacesAPI"
        )
    }

    private func show(_ text: String, of command: SpacesCommand) {
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let capability = capabilityState.capability(for: command)
        output = "\(command.title)  \(time)\nStatus: \(capability.reliability.title)\n\(capability.detail)\n\n\(text)"
    }

    private func output(of command: SpacesCommand) throws -> String {
        switch command {
        case .refresh:
            refresh()
            return try app.spacesOutputFormatter.formattedSpacesOverview(includeMissionControlNames: false) +
                "\n\n" + capabilityState.summary()
        case .screensHaveSeparateSpaces:
            return "screensHaveSeparateSpaces = \(app.spacesAPI.screensHaveSeparateSpaces())"
        case .dataManagedDisplaySpaces:
            return try app.spacesOutputFormatter.jsonString(app.spacesAPI.dataManagedDisplaySpaces())
        case .dataMissionControlAXUIElementData:
            return try app.spacesOutputFormatter.describeAXNode(
                app.spacesAPI.dataMissionControlAXUIElementData(closeAfterCapture: closesMissionControl)
            )
        case .focusedSpace:
            return "focusedSpace = \(try app.spacesAPI.focusedSpace())"
        case .spacesForScreen:
            return try app.spacesOutputFormatter.formattedSelectedScreenSpaces()
        case .activeSpaceOnScreen:
            return "activeSpaceOnScreen = \(try app.spacesAPI.activeSpaceOnScreen(selectedScreen()))"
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
            return try moveWindowToSpace()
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
            return try app.spacesOutputFormatter.formattedSpaceNames(
                app.spacesAPI.missionControlSpaceNames(closeMissionControl: closesMissionControl)
            )
        case .addSpaceToScreen:
            try app.spacesAPI.addSpaceToScreen(selectedScreen(), closeMissionControl: closesMissionControl)
            return "Added a space to the selected display."
        case .gotoSpace:
            try app.spacesAPI.gotoSpace(requiredSpaceID())
            return "Switched to space \(try requiredSpaceID())."
        case .removeSpace:
            try app.spacesAPI.removeSpace(requiredSpaceID(), closeMissionControl: closesMissionControl)
            return "Removed space \(try requiredSpaceID())."
        case .saveMissionControlWaitTime:
            app.settingsService.setSpacesMissionControlWaitTime(app.spacesAPI.missionControlWaitTime)
            app.saveSettings()
            return "Saved Mission Control wait time: \(app.spacesAPI.missionControlWaitTime)s."
        case .startWatcher:
            startSpacesWatcher()
            return "Started spaces watcher."
        case .stopWatcher:
            stopSpacesWatcher()
            return "Stopped spaces watcher."
        }
    }

    private func moveWindowToSpace() throws -> String {
        let windowID = try requiredWindowID()
        let spaceID = try requiredSpaceID()
        let formatter = app.spacesOutputFormatter
        let before = try? app.spacesAPI.windowSpaces(windowID)
        try app.spacesAPI.moveWindowToSpace(windowID: windowID, spaceID: spaceID, force: forcesMove)
        let after = app.switcherCoordinator.placementService.waitForWindow(
            windowID,
            toReach: spaceID,
            spacesAPI: app.spacesAPI,
            timeout: 0.75
        ) ?? (try? app.spacesAPI.windowSpaces(windowID))
        return """
        Window
        \(formatter.formattedWindowSummary(windowID))

        Target
          Space ID \(spaceID)
          Force: \(forcesMove)

        Before
          \(formatter.formattedSpaceIDs(before))

        After
          \(formatter.formattedSpaceIDs(after))

        Verified: \(after?.contains(spaceID) == true)
        """
    }

    // MARK: Input

    func selectedScreen() throws -> SpaceScreenSpecifier {
        guard let displayID else {
            throw HammerspoonSpacesError.invalidScreen("selected")
        }
        return .displayID(displayID)
    }

    private func requiredSpaceID() throws -> SpaceID {
        guard let value = SpaceID(spaceID.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw DesktopCollectionsError.message("Enter a valid Space ID first.")
        }
        return value
    }

    private func requiredWindowID() throws -> WindowID {
        guard let value = WindowID(windowID.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw DesktopCollectionsError.message("Enter a valid Window ID first.")
        }
        return value
    }

    private func applyMissionControlWaitTime() {
        if let value = TimeInterval(waitTime.trimmingCharacters(in: .whitespacesAndNewlines)), value >= 0 {
            app.spacesAPI.missionControlWaitTime = value
        }
    }

    // MARK: Watcher

    private func startSpacesWatcher() {
        guard watcher == nil else {
            return
        }
        watcher = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.recordChange()
        }
    }

    func stopSpacesWatcher() {
        if let watcher {
            NSWorkspace.shared.notificationCenter.removeObserver(watcher)
            self.watcher = nil
        }
    }

    private func recordChange() {
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let focusedSpace: String
        do {
            focusedSpace = String(try app.spacesAPI.focusedSpace())
        } catch {
            focusedSpace = "error: \(error.localizedDescription)"
        }
        watcherEvents = Array((["[\(time)] focusedSpace=\(focusedSpace)"] + watcherEvents).prefix(20))
        output = watcherEvents.joined(separator: "\n")
    }

    func copyOutput() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(output, forType: .string)
        app.setStatus("Copied the output.")
    }
}
