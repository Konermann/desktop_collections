import Foundation

struct ManagedSpaceDescriptor: Equatable {
    var id: SpaceID
    var isUserSpace: Bool
    var isFullscreenSpace: Bool
}

struct ManagedDisplaySpaceDescriptor: Equatable {
    var displayIdentifier: String
    var currentSpaceID: SpaceID?
    var spaces: [ManagedSpaceDescriptor]
}

struct FullscreenSpaceResolution: Equatable {
    var effectiveSpaceIDs: Set<SpaceID>
    var rawSpaceIDs: Set<SpaceID>
    var fullscreenSpaceIDs: Set<SpaceID>
}

struct FullscreenSpaceOriginTracker {
    private var hasObservedInitialDisplays = false
    private var lastActiveUserSpaceByDisplayID: [String: SpaceID] = [:]
    private var liveOriginUserSpaceByFullscreenSpaceID: [SpaceID: SpaceID] = [:]
    private var preexistingFullscreenSpaceIDs: Set<SpaceID> = []
    private var lastUserSpaceByWindowID: [WindowID: SpaceID] = [:]
    private var displayBySpaceID: [SpaceID: String] = [:]
    private var userSpaceIDsByDisplayID: [String: Set<SpaceID>] = [:]
    private var fullscreenSpaceIDs: Set<SpaceID> = []
    private var fallbackUserSpaceByFullscreenSpaceID: [SpaceID: SpaceID] = [:]

    mutating func observeManagedDisplays(_ displays: [ManagedDisplaySpaceDescriptor]) {
        var nextDisplayBySpaceID: [SpaceID: String] = [:]
        var nextUserSpaceIDsByDisplayID: [String: Set<SpaceID>] = [:]
        var nextFullscreenSpaceIDs: Set<SpaceID> = []
        var nextFallbackByFullscreen: [SpaceID: SpaceID] = [:]

        for display in displays {
            var userSpaces: Set<SpaceID> = []
            for (index, space) in display.spaces.enumerated() {
                nextDisplayBySpaceID[space.id] = display.displayIdentifier
                if space.isUserSpace {
                    userSpaces.insert(space.id)
                } else if space.isFullscreenSpace {
                    nextFullscreenSpaceIDs.insert(space.id)
                    if let fallback = Self.fallbackUserSpace(forSpaceAt: index, in: display.spaces) {
                        nextFallbackByFullscreen[space.id] = fallback
                    }
                }
            }
            nextUserSpaceIDsByDisplayID[display.displayIdentifier] = userSpaces
        }

        // Prune removed fullscreen spaces and deleted user spaces.
        liveOriginUserSpaceByFullscreenSpaceID = liveOriginUserSpaceByFullscreenSpaceID.filter { fsID, originID in
            guard nextFullscreenSpaceIDs.contains(fsID),
                  let displayID = nextDisplayBySpaceID[fsID] else {
                return false
            }
            return nextUserSpaceIDsByDisplayID[displayID]?.contains(originID) == true
        }
        preexistingFullscreenSpaceIDs.formIntersection(nextFullscreenSpaceIDs)
        lastUserSpaceByWindowID = lastUserSpaceByWindowID.filter { _, userSpaceID in
            guard let displayID = nextDisplayBySpaceID[userSpaceID] else {
                return false
            }
            return nextUserSpaceIDsByDisplayID[displayID]?.contains(userSpaceID) == true
        }
        lastActiveUserSpaceByDisplayID = lastActiveUserSpaceByDisplayID.filter { displayID, userSpaceID in
            nextUserSpaceIDsByDisplayID[displayID]?.contains(userSpaceID) == true
        }

        let previouslyKnownFullscreenSpaceIDs = fullscreenSpaceIDs
        for display in displays {
            let displayID = display.displayIdentifier
            let displayUserSpaces = nextUserSpaceIDsByDisplayID[displayID] ?? []

            for space in display.spaces where space.isFullscreenSpace {
                let isNewlyAppeared = !previouslyKnownFullscreenSpaceIDs.contains(space.id)
                if !hasObservedInitialDisplays {
                    preexistingFullscreenSpaceIDs.insert(space.id)
                } else if isNewlyAppeared,
                          liveOriginUserSpaceByFullscreenSpaceID[space.id] == nil,
                          let previousUserSpace = lastActiveUserSpaceByDisplayID[displayID],
                          displayUserSpaces.contains(previousUserSpace) {
                    liveOriginUserSpaceByFullscreenSpaceID[space.id] = previousUserSpace
                }
            }

            if let currentSpaceID = display.currentSpaceID {
                if displayUserSpaces.contains(currentSpaceID) {
                    lastActiveUserSpaceByDisplayID[displayID] = currentSpaceID
                } else if nextFullscreenSpaceIDs.contains(currentSpaceID),
                          liveOriginUserSpaceByFullscreenSpaceID[currentSpaceID] == nil,
                          !preexistingFullscreenSpaceIDs.contains(currentSpaceID),
                          let previousUserSpace = lastActiveUserSpaceByDisplayID[displayID],
                          displayUserSpaces.contains(previousUserSpace) {
                    liveOriginUserSpaceByFullscreenSpaceID[currentSpaceID] = previousUserSpace
                }
            }
        }

        hasObservedInitialDisplays = true
        displayBySpaceID = nextDisplayBySpaceID
        userSpaceIDsByDisplayID = nextUserSpaceIDsByDisplayID
        fullscreenSpaceIDs = nextFullscreenSpaceIDs
        fallbackUserSpaceByFullscreenSpaceID = nextFallbackByFullscreen
    }

    mutating func resolveWindowSpaces(
        windowID: WindowID,
        rawSpaceIDs: Set<SpaceID>
    ) -> FullscreenSpaceResolution {
        let userSpaces = rawSpaceIDs.filter { spaceID in
            guard let displayID = displayBySpaceID[spaceID] else {
                return false
            }
            return userSpaceIDsByDisplayID[displayID]?.contains(spaceID) == true
        }
        let fsSpaces = rawSpaceIDs.filter { fullscreenSpaceIDs.contains($0) }

        if userSpaces.count == 1, fsSpaces.isEmpty, let userSpaceID = userSpaces.first {
            lastUserSpaceByWindowID[windowID] = userSpaceID
        }

        guard !fsSpaces.isEmpty else {
            return FullscreenSpaceResolution(
                effectiveSpaceIDs: rawSpaceIDs,
                rawSpaceIDs: rawSpaceIDs,
                fullscreenSpaceIDs: []
            )
        }

        var effectiveSpaceIDs = rawSpaceIDs.subtracting(fsSpaces)
        for fsSpaceID in fsSpaces {
            if let originSpaceID = resolvedOriginUserSpace(
                forFullscreenSpaceID: fsSpaceID,
                windowID: windowID
            ) {
                effectiveSpaceIDs.insert(originSpaceID)
            } else {
                effectiveSpaceIDs.insert(fsSpaceID)
            }
        }

        return FullscreenSpaceResolution(
            effectiveSpaceIDs: effectiveSpaceIDs,
            rawSpaceIDs: rawSpaceIDs,
            fullscreenSpaceIDs: fsSpaces
        )
    }

    func originUserSpace(forFullscreenSpaceID fullscreenSpaceID: SpaceID) -> SpaceID? {
        guard fullscreenSpaceIDs.contains(fullscreenSpaceID),
              let displayID = displayBySpaceID[fullscreenSpaceID],
              let validUserSpaces = userSpaceIDsByDisplayID[displayID] else {
            return nil
        }
        if let liveOrigin = liveOriginUserSpaceByFullscreenSpaceID[fullscreenSpaceID],
           validUserSpaces.contains(liveOrigin) {
            return liveOrigin
        }
        if let fallbackOrigin = fallbackUserSpaceByFullscreenSpaceID[fullscreenSpaceID],
           validUserSpaces.contains(fallbackOrigin) {
            return fallbackOrigin
        }
        return nil
    }

    func isFullscreenSpace(_ spaceID: SpaceID) -> Bool {
        fullscreenSpaceIDs.contains(spaceID)
    }

    mutating func pruneClosedWindows(keeping liveWindowIDs: Set<WindowID>) {
        lastUserSpaceByWindowID = lastUserSpaceByWindowID.filter { liveWindowIDs.contains($0.key) }
    }

    private mutating func resolvedOriginUserSpace(
        forFullscreenSpaceID fullscreenSpaceID: SpaceID,
        windowID: WindowID
    ) -> SpaceID? {
        guard fullscreenSpaceIDs.contains(fullscreenSpaceID),
              let displayID = displayBySpaceID[fullscreenSpaceID],
              let validUserSpaces = userSpaceIDsByDisplayID[displayID] else {
            return nil
        }

        // Priority 1: Live-observed active user Space when this fullscreen Space was created.
        if let liveOrigin = liveOriginUserSpaceByFullscreenSpaceID[fullscreenSpaceID],
           validUserSpaces.contains(liveOrigin) {
            return liveOrigin
        }

        // Priority 2: Last observed user Space of this exact window on the same display.
        if let windowOrigin = lastUserSpaceByWindowID[windowID],
           validUserSpaces.contains(windowOrigin) {
            liveOriginUserSpaceByFullscreenSpaceID[fullscreenSpaceID] = windowOrigin
            return windowOrigin
        }

        // Priority 3: Nearest user Space in managed display order (pre-existing fullscreen Spaces).
        if let fallbackOrigin = fallbackUserSpaceByFullscreenSpaceID[fullscreenSpaceID],
           validUserSpaces.contains(fallbackOrigin) {
            return fallbackOrigin
        }

        return nil
    }

    private static func fallbackUserSpace(
        forSpaceAt index: Int,
        in spaces: [ManagedSpaceDescriptor]
    ) -> SpaceID? {
        if index > 0 {
            for candidateIndex in stride(from: index - 1, through: 0, by: -1) {
                if spaces[candidateIndex].isUserSpace {
                    return spaces[candidateIndex].id
                }
            }
        }
        if index + 1 < spaces.count {
            for candidateIndex in (index + 1)..<spaces.count {
                if spaces[candidateIndex].isUserSpace {
                    return spaces[candidateIndex].id
                }
            }
        }
        return nil
    }
}

final class FullscreenSpaceOriginStore {
    private let lock = NSLock()
    private var tracker = FullscreenSpaceOriginTracker()

    func observeManagedDisplays(_ displays: [ManagedDisplaySpaceDescriptor]) {
        lock.lock()
        defer { lock.unlock() }
        tracker.observeManagedDisplays(displays)
    }

    func resolveWindowSpaces(
        windowID: WindowID,
        rawSpaceIDs: Set<SpaceID>
    ) -> FullscreenSpaceResolution {
        lock.lock()
        defer { lock.unlock() }
        return tracker.resolveWindowSpaces(windowID: windowID, rawSpaceIDs: rawSpaceIDs)
    }

    func originUserSpace(forFullscreenSpaceID fullscreenSpaceID: SpaceID) -> SpaceID? {
        lock.lock()
        defer { lock.unlock() }
        return tracker.originUserSpace(forFullscreenSpaceID: fullscreenSpaceID)
    }

    func isFullscreenSpace(_ spaceID: SpaceID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return tracker.isFullscreenSpace(spaceID)
    }

    func pruneClosedWindows(keeping liveWindowIDs: Set<WindowID>) {
        lock.lock()
        defer { lock.unlock() }
        tracker.pruneClosedWindows(keeping: liveWindowIDs)
    }
}
