import Foundation

enum CollectionWindowAction: Equatable {
    case standardApplication
    case launchApplication
    case createWindow
    case reuseWindow
}

enum CollectionWindowShortcut: Equatable {
    case commandN
    case commandShiftN
}

enum CollectionWindowActivationContext {
    case appSwitcher
    case linkRouting
}

enum CollectionWindowPolicy {
    static func action(
        isEnabled: Bool,
        hasRunningApplication: Bool,
        windowPresence: SwitcherCollectionWindowPresence,
        hasVisibleWindow: Bool,
        context: CollectionWindowActivationContext
    ) -> CollectionWindowAction {
        guard isEnabled else {
            return .standardApplication
        }
        guard hasRunningApplication else {
            return .launchApplication
        }

        switch windowPresence {
        case .present:
            return .reuseWindow
        case .absent:
            return context == .linkRouting && hasVisibleWindow ? .reuseWindow : .createWindow
        case .unknown:
            return hasVisibleWindow ? .reuseWindow : .createWindow
        }
    }

    static func preferredVisibleWindowIDs(
        visibleWindowIDs: Set<WindowID>,
        collectionWindowIDs: Set<WindowID>
    ) -> Set<WindowID> {
        let visibleCollectionWindowIDs = visibleWindowIDs.intersection(collectionWindowIDs)
        return visibleCollectionWindowIDs.isEmpty ? visibleWindowIDs : visibleCollectionWindowIDs
    }

    static func continuesAfterConfigurationTimeout(_ action: CollectionWindowAction) -> Bool {
        switch action {
        case .launchApplication, .createWindow, .reuseWindow:
            // Creation still has its own target-collection window poll before it reports success.
            return true
        case .standardApplication:
            return false
        }
    }

    static func newWindowShortcut(
        bundleIdentifier: String?,
        appName: String
    ) -> CollectionWindowShortcut {
        let identifier = bundleIdentifier?.lowercased() ?? ""
        let name = appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isVisualStudioCode = identifier.contains("vscode") ||
            name == "code" ||
            name.hasPrefix("visual studio code")
        return isVisualStudioCode ? .commandShiftN : .commandN
    }

    static func placementStatus(
        from status: SwitcherAppPlacementStatus,
        appName: String,
        collectionName: String
    ) -> SwitcherAppPlacementStatus {
        guard status.isMisplaced else {
            return status
        }

        let currentLocations = status.note.components(separatedBy: "\n").first ?? "Desktop unknown"
        return SwitcherAppPlacementStatus(
            isMisplaced: false,
            note: "Running",
            detail: "\(appName) already has a window on \(currentLocations), but not in \(collectionName). Activating it creates a window in this collection."
        )
    }
}
