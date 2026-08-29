import Foundation

struct NativeDesktopSpaceMap: Equatable {
    var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]]
    var managedDisplayIDByDisplayID: [String: String]
}

struct NativeDesktopSpaceMapTarget: Equatable {
    var displayID: String
    var managedDisplayIdentifier: String
    var normalizedManagedDisplayIdentifier: String
}

enum NativeDesktopSpaceMapBuilder {
    enum BuildError: LocalizedError, Equatable {
        case duplicateManagedDisplayIdentifier(String)
        case duplicateDisplayID(String)
        case duplicateTargetManagedDisplayIdentifier(String)
        case unresolvedManagedDisplayIdentifier(displayID: String)
        case missingManagedDisplay(displayID: String, managedDisplayIdentifier: String)
        case unexpectedManagedDisplay(String)
        case noUserSpaces(displayID: String, managedDisplayIdentifier: String)

        var errorDescription: String? {
            switch self {
            case .duplicateManagedDisplayIdentifier(let identifier):
                return "Managed Spaces reported duplicate display identifier \(identifier)."
            case .duplicateDisplayID(let displayID):
                return "Desktop Collections received duplicate display ID \(displayID)."
            case .duplicateTargetManagedDisplayIdentifier(let identifier):
                return "Multiple displays mapped to managed Spaces display \(identifier)."
            case .unresolvedManagedDisplayIdentifier(let displayID):
                return "Could not resolve the managed Spaces identifier for display \(displayID)."
            case .missingManagedDisplay(let displayID, let managedDisplayIdentifier):
                return "Could not map display \(displayID) to managed Spaces display \(managedDisplayIdentifier)."
            case .unexpectedManagedDisplay(let identifier):
                return "Managed Spaces reported an unmatched display \(identifier)."
            case .noUserSpaces(let displayID, let managedDisplayIdentifier):
                return "Managed Spaces display \(managedDisplayIdentifier) for display \(displayID) has no normal Spaces."
            }
        }
    }

    static func make<ManagedDisplay, ManagedSpace>(
        managedDisplays: [ManagedDisplay],
        targets: [NativeDesktopSpaceMapTarget],
        displayIdentifier: (ManagedDisplay) -> String,
        spaces: (ManagedDisplay) -> [ManagedSpace],
        spaceID: (ManagedSpace) -> SpaceID,
        isUserSpace: (ManagedSpace) -> Bool
    ) throws -> NativeDesktopSpaceMap {
        var managedIdentifiers = Set<String>()
        for managedDisplay in managedDisplays {
            let identifier = displayIdentifier(managedDisplay)
            guard managedIdentifiers.insert(identifier).inserted else {
                throw BuildError.duplicateManagedDisplayIdentifier(identifier)
            }
        }

        var targetDisplayIDs = Set<String>()
        var targetManagedIdentifiers = Set<String>()
        for target in targets {
            guard targetDisplayIDs.insert(target.displayID).inserted else {
                throw BuildError.duplicateDisplayID(target.displayID)
            }
            guard targetManagedIdentifiers.insert(target.managedDisplayIdentifier).inserted else {
                throw BuildError.duplicateTargetManagedDisplayIdentifier(
                    target.managedDisplayIdentifier
                )
            }
            guard managedIdentifiers.contains(target.managedDisplayIdentifier) else {
                throw BuildError.missingManagedDisplay(
                    displayID: target.displayID,
                    managedDisplayIdentifier: target.managedDisplayIdentifier
                )
            }
        }
        if let unexpectedIdentifier = managedIdentifiers
            .subtracting(targetManagedIdentifiers)
            .sorted()
            .first {
            throw BuildError.unexpectedManagedDisplay(unexpectedIdentifier)
        }

        var desktopMapByManagedDisplayIdentifier: [String: [Int: SpaceID]] = [:]
        var nextDesktopNumber = 1

        for managedDisplay in managedDisplays {
            let identifier = displayIdentifier(managedDisplay)
            var desktopMap: [Int: SpaceID] = [:]
            for space in spaces(managedDisplay) where isUserSpace(space) {
                desktopMap[nextDesktopNumber] = spaceID(space)
                nextDesktopNumber += 1
            }
            desktopMapByManagedDisplayIdentifier[identifier] = desktopMap
        }

        var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]] = [:]
        var managedDisplayIDByDisplayID: [String: String] = [:]
        for target in targets {
            let desktopMap = desktopMapByManagedDisplayIdentifier[target.managedDisplayIdentifier] ?? [:]
            guard !desktopMap.isEmpty else {
                throw BuildError.noUserSpaces(
                    displayID: target.displayID,
                    managedDisplayIdentifier: target.managedDisplayIdentifier
                )
            }

            desktopSpaceIDByDisplayID[target.displayID] = desktopMap
            managedDisplayIDByDisplayID[target.displayID] = target.normalizedManagedDisplayIdentifier
        }

        return NativeDesktopSpaceMap(
            desktopSpaceIDByDisplayID: desktopSpaceIDByDisplayID,
            managedDisplayIDByDisplayID: managedDisplayIDByDisplayID
        )
    }
}
