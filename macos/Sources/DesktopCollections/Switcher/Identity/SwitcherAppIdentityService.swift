import AppKit
import Foundation

/// Where the apps are that the user has put into a collection, Quick Access or the search.
struct ChosenApplicationPaths {
    /// The settings that this was made for.
    var apps: [String: [SwitcherKnownApp]]
    var chosen: Set<String>
    /// The same for what runs: a copy made with Parall runs the app of the original.
    var programs: Set<String>
}

final class SwitcherAppIdentityService {
    var displayNameByPID: [pid_t: String] = [:]
    var iconPathByPID: [pid_t: String] = [:]
    var processIdentityLineCache: [pid_t: String] = [:]
    var parallShortcutAppsCache: [ParallShortcutApp]?
    var equivalentIdentifiersByStoredID: [String: Set<String>] = [:]
    var launchURLByStoredID: [String: URL] = [:]
    var identityQueryByStoredID: [String: SwitcherIdentityQuery] = [:]
    var standardizedPathByRawPath: [String: String] = [:]
    var applicationURLByBundleID: [String: URL] = [:]
    var chosenApplicationPaths: ChosenApplicationPaths?
    var hasOwnWindowsByPath: [String: Bool] = [:]

    func setOverrides(displayNamesByPID: [pid_t: String], iconPathsByPID: [pid_t: String]) {
        self.displayNameByPID = displayNamesByPID
        self.iconPathByPID = iconPathsByPID
    }

    func retainProcessIdentityCache(forProcessIDs processIDs: Set<pid_t>) {
        processIdentityLineCache = processIdentityLineCache.filter { processIDs.contains($0.key) }
    }

    func processIdentityLines(
        forProcessIDs processIDs: [pid_t],
        fetchMissing: ([pid_t]) -> [pid_t: String],
        sanitizeFetchedLine: (String) -> String
    ) -> [pid_t: String] {
        let uniqueProcessIDs = Array(Set(processIDs)).sorted()
        guard !uniqueProcessIDs.isEmpty else {
            return [:]
        }

        let missingProcessIDs = uniqueProcessIDs.filter { processIdentityLineCache[$0] == nil }
        if !missingProcessIDs.isEmpty {
            let sanitizedLines = fetchMissing(missingProcessIDs).mapValues(sanitizeFetchedLine)
            processIdentityLineCache.merge(sanitizedLines) { _, new in new }
        }

        return uniqueProcessIDs.reduce(into: [pid_t: String]()) { result, processID in
            if let line = processIdentityLineCache[processID] {
                result[processID] = line
            }
        }
    }

    func clearCaches() {
        parallShortcutAppsCache = nil
        processIdentityLineCache.removeAll()
        displayNameByPID.removeAll()
        iconPathByPID.removeAll()
        equivalentIdentifiersByStoredID.removeAll()
        launchURLByStoredID.removeAll()
        identityQueryByStoredID.removeAll()
        standardizedPathByRawPath.removeAll()
        applicationURLByBundleID.removeAll()
        chosenApplicationPaths = nil
        hasOwnWindowsByPath.removeAll()
    }
}
