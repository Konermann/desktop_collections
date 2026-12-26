import CoreGraphics
import Foundation

enum SwitcherWindowInfoIndex {
    private static let layerKey = kCGWindowLayer as String
    private static let ownerPIDKey = kCGWindowOwnerPID as String
    private static let alphaKey = kCGWindowAlpha as String
    private static let boundsKey = kCGWindowBounds as String
    private static let numberKey = kCGWindowNumber as String

    static func windowIDsByProcessID(from windowInfo: [[String: Any]]) -> [pid_t: [WindowID]] {
        var result: [pid_t: [WindowID]] = [:]
        var seenByPID: [pid_t: Set<WindowID>] = [:]
        for window in windowInfo {
            guard let layer = SwitcherActivationService.intValue(window[layerKey]),
                  layer == 0,
                  let ownerPID = SwitcherActivationService.processIDValue(window[ownerPIDKey]) else {
                continue
            }
            if let alpha = SwitcherActivationService.cgFloatValue(window[alphaKey]),
               alpha <= 0.05 {
                continue
            }
            guard let bounds = window[boundsKey] as? [String: Any],
                  let width = SwitcherActivationService.cgFloatValue(bounds["Width"]),
                  let height = SwitcherActivationService.cgFloatValue(bounds["Height"]),
                  width > 32 && height > 32,
                  let windowNumber = uint32Value(window[numberKey]) else {
                continue
            }
            if seenByPID[ownerPID, default: []].insert(windowNumber).inserted {
                result[ownerPID, default: []].append(windowNumber)
            }
        }
        return result
    }

    private static func uint32Value(_ value: Any?) -> UInt32? {
        if let number = value as? NSNumber {
            return number.uint32Value
        }
        if let int = value as? Int {
            return UInt32(int)
        }
        if let uint32 = value as? UInt32 {
            return uint32
        }
        return nil
    }
}

struct SwitcherKnownWindows: Equatable {
    var ids: Set<WindowID>
    var spaceIDs: Set<SpaceID>
    var spaceIDsByWindowID: [WindowID: Set<SpaceID>]
    var rawSpaceIDsByWindowID: [WindowID: Set<SpaceID>] = [:]
    var fullscreenSpaceIDsByWindowID: [WindowID: Set<SpaceID>] = [:]
    var isComplete: Bool

    var rawSpaceIDs: Set<SpaceID> {
        rawSpaceIDsByWindowID.isEmpty
            ? spaceIDs
            : Set(rawSpaceIDsByWindowID.values.flatMap { $0 })
    }
}

enum SwitcherKnownWindowsBuilder {
    static func make(
        ids: Set<WindowID>,
        spaceIDsForWindowID: (WindowID) throws -> [SpaceID],
        resolveWindowSpaces: ((WindowID, Set<SpaceID>) -> FullscreenSpaceResolution)? = nil
    ) -> SwitcherKnownWindows {
        var isComplete = true
        var spaceIDsByWindowID: [WindowID: Set<SpaceID>] = [:]
        var rawSpaceIDsByWindowID: [WindowID: Set<SpaceID>] = [:]
        var fullscreenSpaceIDsByWindowID: [WindowID: Set<SpaceID>] = [:]
        for windowID in ids {
            do {
                let rawSpaces = Set(try spaceIDsForWindowID(windowID))
                if let resolveWindowSpaces {
                    let resolution = resolveWindowSpaces(windowID, rawSpaces)
                    spaceIDsByWindowID[windowID] = resolution.effectiveSpaceIDs
                    rawSpaceIDsByWindowID[windowID] = resolution.rawSpaceIDs
                    if !resolution.fullscreenSpaceIDs.isEmpty {
                        fullscreenSpaceIDsByWindowID[windowID] = resolution.fullscreenSpaceIDs
                    }
                } else {
                    spaceIDsByWindowID[windowID] = rawSpaces
                    rawSpaceIDsByWindowID[windowID] = rawSpaces
                }
            } catch {
                isComplete = false
                spaceIDsByWindowID[windowID] = []
                rawSpaceIDsByWindowID[windowID] = []
            }
        }
        return SwitcherKnownWindows(
            ids: ids,
            spaceIDs: Set(spaceIDsByWindowID.values.flatMap { $0 }),
            spaceIDsByWindowID: spaceIDsByWindowID,
            rawSpaceIDsByWindowID: rawSpaceIDsByWindowID,
            fullscreenSpaceIDsByWindowID: fullscreenSpaceIDsByWindowID,
            isComplete: isComplete
        )
    }
}
