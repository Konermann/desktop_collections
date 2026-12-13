import ApplicationServices
import Foundation

final class SpacesDiagnosticsCapabilityState {
    private unowned let app: AppCoordinator
    private var runtimeCapabilities: [SpacesCommand: SpacesCommandCapability] = [:]

    init(app: AppCoordinator) {
        self.app = app
    }

    func capability(for command: SpacesCommand) -> SpacesCommandCapability {
        runtimeCapabilities[command] ?? SpacesCommandCapabilityCatalog.capability(
            for: command,
            api: app.spacesAPI.capabilities(),
            accessibilityTrusted: AXIsProcessTrusted(),
            macOSMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        )
    }

    func clearRuntimeFailure(for command: SpacesCommand) {
        runtimeCapabilities.removeValue(forKey: command)
    }

    func recordFailure(command: SpacesCommand, error: Error) {
        guard let error = error as? HammerspoonSpacesError else {
            return
        }

        switch error {
        case .missingSymbol, .skylightUnavailable, .coreDockUnavailable:
            runtimeCapabilities[command] = SpacesCommandCapability(
                reliability: .unavailable,
                detail: error.localizedDescription
            )
        case .managedSpacesUnavailable, .missionControlUnavailable,
             .accessibilityActionFailed, .privateAPIFailed:
            runtimeCapabilities[command] = SpacesCommandCapability(
                reliability: .knownIssue,
                detail: "Failed on this Mac: \(error.localizedDescription)"
            )
        case .invalidScreen, .screenNotFound, .spaceNotFound, .invalidSpaceType:
            break
        }
    }

    func summary() -> String {
        var lines = [
            "Capability status on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            ""
        ]
        for reliability in [
            SpacesCommandReliability.available,
            .experimental,
            .knownIssue,
            .unavailable
        ] {
            let commands = SpacesCommand.allCases.filter {
                capability(for: $0).reliability == reliability
            }
            guard !commands.isEmpty else {
                continue
            }
            lines.append("\(reliability.title):")
            for command in commands {
                lines.append("  \(command.title): \(capability(for: command).detail)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
