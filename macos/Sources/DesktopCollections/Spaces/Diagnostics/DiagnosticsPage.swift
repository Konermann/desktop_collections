import SwiftUI

struct DiagnosticsPage: View {
    @ObservedObject var controller: SpacesDiagnosticsController
    let system: SystemController
    let motion: MotionSettingsController

    var body: some View {
        SettingsPage {
            files
            animations
            target
            output
            commands
        }
    }

    private var files: some View {
        SettingsSection("Files", note: "Read the log before you share it. It can contain the names of apps and collections.") {
            SettingsBox {
                SettingsRow(title: "Log") {
                    Button("Copy", action: system.copyLog)
                    Button("Show in Finder", action: system.showLogInFinder)
                    Button("Clear...", action: system.askToClearLog)
                        .buttonStyle(.danger)
                }
                SettingsDivider()
                SettingsRow(title: "Settings") {
                    Button("Show in Finder", action: system.showSettingsFileInFinder)
                }
            }
        }
    }

    private var animations: some View {
        SettingsSection("Animations", note: "Sliders for how fast and how strong the settings move. You see the effect at once.") {
            SettingsBox {
                SettingsRow(title: "Speed and strength") {
                    Button("Fine-Tune...", action: motion.show)
                }
            }
        }
    }

    // MARK: Spaces

    private var target: some View {
        SettingsSection("Spaces", note: "Shows what macOS reports about desktops. You need this only to track down a problem.") {
            SettingsBox {
                SettingsRow(title: "Display") {
                    Picker("Display", selection: $controller.displayID) {
                        ForEach(controller.displays) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                SettingsDivider()
                SettingsRow(title: "Space ID") {
                    field("Space ID", $controller.spaceID)
                }
                SettingsDivider()
                SettingsRow(title: "Window ID") {
                    Menu("Choose") {
                        ForEach(controller.windows) { window in
                            Button(window.title) { controller.windowID = String(window.id) }
                        }
                    }
                    .fixedSize()
                    field("Window ID", $controller.windowID)
                }
                SettingsDivider()
                SettingsSwitch(title: "Move windows from and to special spaces too", isOn: controller.forcesMove) {
                    controller.forcesMove = $0
                }
                SettingsDivider()
                SettingsSwitch(title: "Close Mission Control after a command", isOn: controller.closesMissionControl) {
                    controller.closesMissionControl = $0
                }
                SettingsDivider()
                SettingsRow(title: "Seconds to wait for Mission Control") {
                    field("Seconds", $controller.waitTime)
                }
            }
        }
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textFieldStyle(.roundedBorder)
            .frame(width: 110)
            .accessibilityLabel(title)
    }

    private var output: some View {
        SettingsSection(
            title: "Output",
            accessory: {
                Button("Copy Output", action: controller.copyOutput)
            },
            content: {
                SettingsBox {
                    OutputText(text: controller.output).frame(height: 260)
                }
            }
        )
    }

    private var commands: some View {
        SettingsSection("Commands") {
            HStack(spacing: 16) {
                ForEach(SpacesCommandReliability.allCases, id: \.self) { reliability in
                    Label {
                        Text(reliability.title)
                    } icon: {
                        symbol(reliability)
                    }
                }
            }
            .font(.callout)
            ForEach(SpacesCommand.groups, id: \.title) { group in
                Text(group.title)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(group.commands, id: \.self, content: button)
                }
            }
        }
    }

    @ViewBuilder
    private func button(_ command: SpacesCommand) -> some View {
        if command.isIrreversible {
            standardButton(command).buttonStyle(.danger)
        } else {
            standardButton(command)
        }
    }

    @ViewBuilder
    private func standardButton(_ command: SpacesCommand) -> some View {
        if let capability = controller.capabilities[command] {
            Button {
                controller.choose(command)
            } label: {
                Label {
                    Text(command.title).lineLimit(1)
                } icon: {
                    symbol(capability.reliability)
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(!capability.isEnabled)
            .help("\(command.help)\n\n\(capability.reliability.title): \(capability.detail)")
        }
    }

    private func symbol(_ reliability: SpacesCommandReliability) -> some View {
        switch reliability {
        case .available: Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
        case .experimental: Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
        case .knownIssue: Image(systemName: "exclamationmark.octagon.fill").foregroundColor(.red)
        case .unavailable: Image(systemName: "xmark.circle.fill").foregroundColor(.red)
        }
    }
}

/// Text that can be very long, which is too much for a label.
private struct OutputText: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.drawsBackground = false
            textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            textView.textContainerInset = NSSize(width: 9, height: 10)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else {
            return
        }
        textView.string = text
        textView.scrollToBeginningOfDocument(nil)
    }
}

extension SpacesCommand {
    static let groups: [(title: String, commands: [SpacesCommand])] = [
        ("Spaces", [
            .refresh, .screensHaveSeparateSpaces, .focusedSpace, .allSpaces, .activeSpaces, .spacesForScreen,
            .activeSpaceOnScreen, .spaceDisplay, .spaceType, .dataManagedDisplaySpaces
        ]),
        ("Windows", [.windowsForSpace, .windowSpaces, .moveWindowToSpace]),
        ("Mission Control", [
            .toggleMissionControl, .openMissionControl, .closeMissionControl, .missionControlSpaceNames,
            .addSpaceToScreen, .gotoSpace, .removeSpace, .toggleShowDesktop, .toggleAppExpose, .toggleLaunchPad
        ]),
        ("More", [.dataMissionControlAXUIElementData, .saveMissionControlWaitTime, .startWatcher, .stopWatcher])
    ]

    var isIrreversible: Bool {
        self == .removeSpace
    }

    var help: String {
        switch self {
        case .refresh: "Reads displays, windows and spaces again."
        case .screensHaveSeparateSpaces: "Reports whether macOS gives each display its own spaces."
        case .dataManagedDisplaySpaces: "Prints the raw data of SLSCopyManagedDisplaySpaces."
        case .dataMissionControlAXUIElementData: "Opens Mission Control and prints its Accessibility tree."
        case .focusedSpace: "Prints the ID of the focused space."
        case .spacesForScreen: "Prints all spaces of the selected display."
        case .activeSpaceOnScreen: "Prints the visible space of the selected display."
        case .activeSpaces: "Prints the visible space of each display."
        case .allSpaces: "Prints every space, by display."
        case .spaceDisplay: "Finds the display of the Space ID."
        case .spaceType: "Prints whether the Space ID is a desktop or a full-screen space."
        case .windowsForSpace: "Lists the windows on the Space ID."
        case .windowSpaces: "Lists the spaces that contain the Window ID."
        case .moveWindowToSpace: "Moves the Window ID to the Space ID and checks the result."
        case .toggleShowDesktop: "Asks the Dock to show the desktop, or the windows again."
        case .toggleMissionControl: "Asks the Dock to open or close Mission Control."
        case .openMissionControl: "Opens Mission Control if it is closed."
        case .closeMissionControl: "Closes Mission Control if it is open."
        case .toggleAppExpose: "Asks the Dock to show the windows of the active app."
        case .toggleLaunchPad: "Asks the Dock to open Launchpad, on macOS versions that have it."
        case .missionControlSpaceNames: "Reads the names of the spaces in Mission Control."
        case .addSpaceToScreen: "Adds a space to the selected display."
        case .gotoSpace: "Switches to the Space ID."
        case .removeSpace: "Removes the Space ID."
        case .saveMissionControlWaitTime: "Keeps the seconds to wait for Mission Control."
        case .startWatcher: "Prints the focused space each time it changes."
        case .stopWatcher: "Stops printing changes."
        }
    }
}
