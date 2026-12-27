import CoreGraphics
import Foundation

/// What adding and removing desktops needs from macOS. Tests bring desktops of their own.
protocol DesktopSpaces: AnyObject {
    /// In the order of Mission Control, without full-screen apps.
    func desktops(on displayID: String) throws -> [SpaceID]
    func exists(_ spaceID: SpaceID) -> Bool
    func isVisible(_ spaceID: SpaceID) -> Bool
    func addDesktop(on displayID: String) throws
    func removeDesktop(_ spaceID: SpaceID) throws
    func closeMissionControl() throws
}

extension HammerspoonSpaces: DesktopSpaces {
    func desktops(on displayID: String) throws -> [SpaceID] {
        try spacesForScreen(screen(displayID)).filter { try spaceType($0) == .user }
    }

    func exists(_ spaceID: SpaceID) -> Bool {
        (try? spaceDisplay(spaceID)) != nil
    }

    func isVisible(_ spaceID: SpaceID) -> Bool {
        (try? activeSpaces())?.values.contains(spaceID) == true
    }

    func addDesktop(on displayID: String) throws {
        try addSpaceToScreen(screen(displayID), closeMissionControl: false)
    }

    func removeDesktop(_ spaceID: SpaceID) throws {
        try removeSpace(spaceID, closeMissionControl: false)
    }

    private func screen(_ displayID: String) throws -> SpaceScreenSpecifier {
        guard let displayID = CGDirectDisplayID(displayID) else {
            throw HammerspoonSpacesError.invalidScreen(displayID)
        }
        return .displayID(displayID)
    }
}

/// Adds and removes desktops with the buttons of Mission Control, because macOS offers apps no other way.
/// Works off one change after the other, and never on the main thread.
final class DesktopChanger {
    struct Change {
        /// How many desktops each display gets.
        var additions: [String: Int] = [:]
        var removals: [SpaceID] = []
    }

    struct Result {
        /// By display, in the order of Mission Control.
        var added: [String: [SpaceID]] = [:]
        var problems: [String] = []
    }

    private let spaces: DesktopSpaces
    private let animationTime: TimeInterval
    private let patience: TimeInterval
    private let queue = DispatchQueue(label: "io.github.konermann.desktopcollections.desktop-changer")

    /// - Parameter patience: How long macOS may take for one desktop.
    init(spaces: DesktopSpaces, animationTime: TimeInterval = 0.8, patience: TimeInterval = 2) {
        self.spaces = spaces
        self.animationTime = animationTime
        self.patience = patience
    }

    func isVisible(_ spaceID: SpaceID) -> Bool {
        spaces.isVisible(spaceID)
    }

    func perform(_ change: Change, completion: @escaping (Result) -> Void) {
        queue.async { [self] in
            let result = work(on: change)
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    private func work(on change: Change) -> Result {
        var result = Result()
        defer { try? spaces.closeMissionControl() }
        for (displayID, count) in change.additions.sorted(by: { $0.key < $1.key }) {
            do {
                for _ in 0..<count {
                    result.added[displayID, default: []].append(try add(on: displayID))
                }
            } catch {
                result.problems.append(error.localizedDescription)
            }
        }
        for spaceID in change.removals {
            do {
                try remove(spaceID)
            } catch {
                result.problems.append(error.localizedDescription)
            }
        }
        return result
    }

    private func add(on displayID: String) throws -> SpaceID {
        let known = try spaces.desktops(on: displayID)
        try spaces.addDesktop(on: displayID)
        var added: SpaceID?
        guard wait(until: {
            added = try? spaces.desktops(on: displayID).first { !known.contains($0) }
            return added != nil
        }), let added else {
            throw DesktopCollectionsError.message("macOS did not add a desktop.")
        }
        return added
    }

    private func remove(_ spaceID: SpaceID) throws {
        // macOS keeps a desktop that is visible. The switch to another one takes a moment, and Mission Control
        // does not open before its animation is over.
        if spaces.isVisible(spaceID) {
            guard wait(until: { !spaces.isVisible(spaceID) }) else {
                throw DesktopCollectionsError.message("macOS cannot remove a desktop that you see.")
            }
            Thread.sleep(forTimeInterval: animationTime)
        }
        try spaces.removeDesktop(spaceID)
        guard wait(until: { !spaces.exists(spaceID) }) else {
            throw DesktopCollectionsError.message("macOS did not remove the desktop.")
        }
    }

    private func wait(until isDone: () -> Bool) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + patience
        while !isDone() {
            guard ProcessInfo.processInfo.systemUptime < deadline else {
                return false
            }
            Thread.sleep(forTimeInterval: min(0.08, patience / 10))
        }
        return true
    }
}
