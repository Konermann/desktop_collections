import AppKit
import Foundation

final class SwitcherAppIdentityService {
    var displayNameByPID: [pid_t: String] = [:]
    var iconPathByPID: [pid_t: String] = [:]
    var processCommandLineCache: [pid_t: String] = [:]
    var processEnvironmentLineCache: [pid_t: String] = [:]
    var parallShortcutAppsCache: [ParallShortcutApp]?

    func setOverrides(displayNamesByPID: [pid_t: String], iconPathsByPID: [pid_t: String]) {
        self.displayNameByPID = displayNamesByPID
        self.iconPathByPID = iconPathsByPID
    }

    func processInspectionLines(
        forProcessIDs processIDs: [pid_t],
        includeEnvironment: Bool,
        fetchMissing: ([pid_t], Bool) -> [pid_t: String]
    ) -> [pid_t: String] {
        let uniqueProcessIDs = Array(Set(processIDs)).sorted()
        guard !uniqueProcessIDs.isEmpty else {
            return [:]
        }

        let cache = includeEnvironment ? processEnvironmentLineCache : processCommandLineCache
        let missingProcessIDs = uniqueProcessIDs.filter { cache[$0] == nil }
        if !missingProcessIDs.isEmpty {
            let fetchedLines = fetchMissing(missingProcessIDs, includeEnvironment)
            if includeEnvironment {
                processEnvironmentLineCache.merge(fetchedLines) { _, new in new }
            } else {
                processCommandLineCache.merge(fetchedLines) { _, new in new }
            }
        }

        let updatedCache = includeEnvironment ? processEnvironmentLineCache : processCommandLineCache
        return uniqueProcessIDs.reduce(into: [pid_t: String]()) { result, processID in
            if let line = updatedCache[processID] {
                result[processID] = line
            }
        }
    }

    func clearCaches() {
        parallShortcutAppsCache = nil
        processCommandLineCache.removeAll()
        processEnvironmentLineCache.removeAll()
        displayNameByPID.removeAll()
        iconPathByPID.removeAll()
    }
}
