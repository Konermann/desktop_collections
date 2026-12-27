import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation

// The API surface and portions of this private macOS Spaces integration are
// adapted from Hammerspoon's MIT-licensed hs.spaces module. See THIRD_PARTY_NOTICES.md.

enum HammerspoonSpacesError: LocalizedError {
    case missingSymbol(String)
    case skylightUnavailable
    case coreDockUnavailable
    case managedSpacesUnavailable
    case invalidScreen(String)
    case screenNotFound(String)
    case spaceNotFound(SpaceID)
    case invalidSpaceType(Int32)
    case missionControlUnavailable(String)
    case accessibilityActionFailed(String, AXError)
    case privateAPIFailed(String, CGError)

    var errorDescription: String? {
        switch self {
        case .missingSymbol(let symbol):
            return "Could not load private symbol \(symbol)."
        case .skylightUnavailable:
            return "Could not open the SkyLight private framework."
        case .coreDockUnavailable:
            return "Could not load CoreDockSendNotification."
        case .managedSpacesUnavailable:
            return "SLSCopyManagedDisplaySpaces returned nil."
        case .invalidScreen(let value):
            return "Invalid screen specification: \(value)."
        case .screenNotFound(let value):
            return "Screen not found in managed displays: \(value)."
        case .spaceNotFound(let spaceID):
            return "Space \(spaceID) was not found in managed displays."
        case .invalidSpaceType(let type):
            return "Unknown space type \(type)."
        case .missionControlUnavailable(let message):
            return message
        case .accessibilityActionFailed(let action, let error):
            return "\(action) failed with AX error \(error.rawValue)."
        case .privateAPIFailed(let action, let error):
            return "\(action) failed with CGError \(error.rawValue)."
        }
    }
}

enum SpaceScreenSpecifier {
    case main
    case primary
    case uuid(String)
    case displayID(CGDirectDisplayID)
    case screen(NSScreen)
}

enum SpaceKind: Equatable {
    case user
    case fullscreen
    case other(Int32)

    init(rawValue: Int32) {
        switch rawValue {
        case 0:
            self = .user
        case 4:
            self = .fullscreen
        default:
            self = .other(rawValue)
        }
    }

    var rawValue: Int32 {
        switch self {
        case .user:
            return 0
        case .fullscreen:
            return 4
        case .other(let value):
            return value
        }
    }

    var displayName: String {
        switch self {
        case .user:
            return "user"
        case .fullscreen:
            return "fullscreen"
        case .other(let value):
            return "other(\(value))"
        }
    }
}

struct ManagedSpace: Equatable {
    let id: SpaceID
    let kind: SpaceKind
    let raw: [String: Any]

    static func == (lhs: ManagedSpace, rhs: ManagedSpace) -> Bool {
        lhs.id == rhs.id && lhs.kind == rhs.kind
    }
}

struct ManagedDisplaySpaces {
    let displayIdentifier: String
    let currentSpaceID: SpaceID?
    let spaces: [ManagedSpace]
    let raw: [String: Any]
}

struct MissionControlAXNode {
    let role: String?
    let subrole: String?
    let identifier: String?
    let description: String?
    let displayID: Int?
    let children: [MissionControlAXNode]
}

final class HammerspoonSpaces {
    var missionControlWaitTime: TimeInterval = 0.3

    private let symbols = SkyLightSymbols()

    func capabilities() -> SpacesAPICapabilities {
        let compatibilityMoveAvailable = symbols.spaceSetCompatID != nil && symbols.setWindowListWorkspace != nil
        return SpacesAPICapabilities(
            managedSpaces: symbols.copyManagedDisplaySpaces != nil,
            focusedSpace: symbols.getActiveSpace != nil,
            windowListing: symbols.copyWindowsWithOptionsAndTags != nil && symbols.spaceGetType != nil,
            windowSpaces: symbols.copySpacesForWindows != nil,
            windowMovement: symbols.copySpacesForWindows != nil &&
                symbols.spaceGetType != nil &&
                (compatibilityMoveAvailable || symbols.moveWindowsToManagedSpace != nil),
            dockNotifications: symbols.coreDockSendNotification != nil
        )
    }

    func screensHaveSeparateSpaces() -> Bool {
        NSScreen.screensHaveSeparateSpaces
    }

    func dataManagedDisplaySpaces() throws -> [[String: Any]] {
        guard let copyManagedDisplaySpaces = symbols.copyManagedDisplaySpaces else {
            throw HammerspoonSpacesError.missingSymbol("SLSCopyManagedDisplaySpaces")
        }

        guard let unmanaged = copyManagedDisplaySpaces(symbols.connectionID) else {
            throw HammerspoonSpacesError.managedSpacesUnavailable
        }

        let array = unmanaged.takeRetainedValue() as NSArray
        return array.compactMap { $0 as? [String: Any] }
    }

    func managedDisplaySpaces() throws -> [ManagedDisplaySpaces] {
        try dataManagedDisplaySpaces().compactMap { display in
            guard let identifier = display["Display Identifier"] as? String else {
                return nil
            }

            let currentSpace = display["Current Space"] as? [String: Any]
            let currentSpaceID = Self.spaceID(from: currentSpace?["ManagedSpaceID"])
            let rawSpaces = display["Spaces"] as? [[String: Any]] ?? []
            let spaces = rawSpaces.compactMap { rawSpace -> ManagedSpace? in
                guard let id = Self.spaceID(from: rawSpace["ManagedSpaceID"]) else {
                    return nil
                }
                let type = Self.int32(from: rawSpace["type"]) ?? -1
                return ManagedSpace(id: id, kind: SpaceKind(rawValue: type), raw: rawSpace)
            }

            return ManagedDisplaySpaces(
                displayIdentifier: identifier,
                currentSpaceID: currentSpaceID,
                spaces: spaces,
                raw: display
            )
        }
    }

    func focusedSpace() throws -> SpaceID {
        guard let getActiveSpace = symbols.getActiveSpace else {
            throw HammerspoonSpacesError.missingSymbol("SLSGetActiveSpace")
        }
        return getActiveSpace(symbols.connectionID)
    }

    func spacesForScreen(_ screen: SpaceScreenSpecifier = .main) throws -> [SpaceID] {
        let identifier = try managedDisplayIdentifier(for: screen)
        guard let display = try managedDisplaySpaces().first(where: { $0.displayIdentifier == identifier }) else {
            throw HammerspoonSpacesError.screenNotFound(identifier)
        }
        return display.spaces.map(\.id)
    }

    func allSpaces() throws -> [String: [SpaceID]] {
        Dictionary(uniqueKeysWithValues: try managedDisplaySpaces().map { display in
            (normalizedDisplayIdentifier(display.displayIdentifier), display.spaces.map(\.id))
        })
    }

    func activeSpaceOnScreen(_ screen: SpaceScreenSpecifier = .main) throws -> SpaceID {
        let identifier = try managedDisplayIdentifier(for: screen)
        guard let display = try managedDisplaySpaces().first(where: { $0.displayIdentifier == identifier }) else {
            throw HammerspoonSpacesError.screenNotFound(identifier)
        }
        guard let currentSpaceID = display.currentSpaceID,
              display.spaces.contains(where: { $0.id == currentSpaceID }) else {
            throw HammerspoonSpacesError.spaceNotFound(display.currentSpaceID ?? 0)
        }
        return currentSpaceID
    }

    func activeSpaces() throws -> [String: SpaceID] {
        Dictionary(uniqueKeysWithValues: try managedDisplaySpaces().compactMap { display in
            guard let currentSpaceID = display.currentSpaceID else {
                return nil
            }
            return (normalizedDisplayIdentifier(display.displayIdentifier), currentSpaceID)
        })
    }

    func spaceDisplay(_ spaceID: SpaceID) throws -> String {
        for display in try managedDisplaySpaces() {
            if display.spaces.contains(where: { $0.id == spaceID }) {
                return normalizedDisplayIdentifier(display.displayIdentifier)
            }
        }
        throw HammerspoonSpacesError.spaceNotFound(spaceID)
    }

    func spaceType(_ spaceID: SpaceID) throws -> SpaceKind {
        for display in try managedDisplaySpaces() {
            if let space = display.spaces.first(where: { $0.id == spaceID }) {
                return space.kind
            }
        }
        throw HammerspoonSpacesError.spaceNotFound(spaceID)
    }

    func windowsForSpace(_ spaceID: SpaceID, includeMinimized: Bool = true) throws -> [WindowID] {
        let spaceKind = try spaceType(spaceID)
        guard spaceKind == .user || spaceKind == .fullscreen else {
            throw HammerspoonSpacesError.invalidSpaceType(spaceKind.rawValue)
        }
        return try windowsForKnownValidSpace(spaceID, includeMinimized: includeMinimized)
    }

    func windowsForKnownValidSpace(_ spaceID: SpaceID, includeMinimized: Bool = true) throws -> [WindowID] {
        guard let copyWindows = symbols.copyWindowsWithOptionsAndTags else {
            throw HammerspoonSpacesError.missingSymbol("SLSCopyWindowsWithOptionsAndTags")
        }

        let spaces = [NSNumber(value: spaceID)] as CFArray
        var setTags: UInt64 = 0
        var clearTags: UInt64 = 0
        let options: UInt32 = includeMinimized ? 0x7 : 0x2
        guard let unmanaged = copyWindows(symbols.connectionID, 0, spaces, options, &setTags, &clearTags) else {
            throw HammerspoonSpacesError.managedSpacesUnavailable
        }

        return (unmanaged.takeRetainedValue() as NSArray).compactMap { value in
            Self.windowID(from: value)
        }
    }

    func windowSpaces(_ windowID: WindowID) throws -> [SpaceID] {
        guard let copySpacesForWindows = symbols.copySpacesForWindows else {
            throw HammerspoonSpacesError.missingSymbol("SLSCopySpacesForWindows")
        }

        let windows = [NSNumber(value: windowID)] as CFArray
        guard let unmanaged = copySpacesForWindows(symbols.connectionID, 0x7, windows) else {
            throw HammerspoonSpacesError.managedSpacesUnavailable
        }

        return (unmanaged.takeRetainedValue() as NSArray).compactMap { value in
            Self.spaceID(from: value)
        }
    }

    func moveWindowToSpace(windowID: WindowID, spaceID: SpaceID, force: Bool = false) throws {
        guard let spaceGetType = symbols.spaceGetType else {
            throw HammerspoonSpacesError.missingSymbol("SLSSpaceGetType")
        }

        if spaceGetType(symbols.connectionID, spaceID) != 0 && !force {
            throw HammerspoonSpacesError.invalidSpaceType(spaceGetType(symbols.connectionID, spaceID))
        }

        let currentSpaces = try windowSpaces(windowID)
        guard !currentSpaces.contains(spaceID) else {
            return
        }

        if let sourceSpace = currentSpaces.first,
           spaceGetType(symbols.connectionID, sourceSpace) != 0,
           !force {
            throw HammerspoonSpacesError.invalidSpaceType(spaceGetType(symbols.connectionID, sourceSpace))
        }

        var compatibilityError: Error?
        if Self.isMacOSSonoma145OrNewer,
           let spaceSetCompatID = symbols.spaceSetCompatID,
           let setWindowListWorkspace = symbols.setWindowListWorkspace {
            var mutableWindowID = windowID
            let workspace = Int32(bitPattern: 0x7961_6265)
            let setCompatResult = spaceSetCompatID(symbols.connectionID, spaceID, workspace)
            if setCompatResult == .success {
                let moveResult = setWindowListWorkspace(symbols.connectionID, &mutableWindowID, 1, workspace)
                let clearCompatResult = spaceSetCompatID(symbols.connectionID, spaceID, 0)
                if moveResult == .success {
                    if clearCompatResult != .success {
                        desktopCollectionsDebugLog(
                            "compat clear failed window=\(windowID) target=\(spaceID) error=CGError(\(clearCompatResult.rawValue)); treating move as submitted",
                            category: "Placement"
                        )
                    }
                    return
                }

                compatibilityError = HammerspoonSpacesError.privateAPIFailed("SLSSetWindowListWorkspace", moveResult)
            } else {
                compatibilityError = HammerspoonSpacesError.privateAPIFailed("SLSSpaceSetCompatID(set)", setCompatResult)
            }

            desktopCollectionsDebugLog(
                "compat move failed window=\(windowID) target=\(spaceID) error=\(compatibilityError?.localizedDescription ?? "unknown"); trying SLSMoveWindowsToManagedSpace",
                category: "Placement"
            )
        }

        guard let moveWindows = symbols.moveWindowsToManagedSpace else {
            if let compatibilityError {
                throw compatibilityError
            }
            throw HammerspoonSpacesError.missingSymbol("SLSMoveWindowsToManagedSpace")
        }

        let windows = [NSNumber(value: windowID)] as CFArray
        moveWindows(symbols.connectionID, windows, spaceID)
    }

    func toggleShowDesktop() throws {
        try coreDockSendNotification("com.apple.showdesktop.awake")
    }

    func toggleMissionControl() throws {
        try coreDockSendNotification("com.apple.expose.awake")
    }

    func toggleAppExpose() throws {
        try coreDockSendNotification("com.apple.expose.front.awake")
    }

    func toggleLaunchPad() throws {
        try coreDockSendNotification("com.apple.launchpad.toggle")
    }

    func openMissionControl() throws {
        if missionControlGroup(waitUpTo: 0.05) == nil {
            try toggleMissionControl()
        }
    }

    func closeMissionControl() throws {
        if AXUIElement.waitingLonger({ missionControlGroup(waitUpTo: 0.05) }) != nil {
            try toggleMissionControl()
        }
    }

    /// Opens Mission Control if needed, runs `work` and closes Mission Control again if asked to.
    private func withMissionControl<T>(close: Bool, _ work: () throws -> T) throws -> T {
        guard AXIsProcessTrusted() else {
            // Mission Control would open, but its buttons could not be found, so it would stay open.
            throw HammerspoonSpacesError.missionControlUnavailable("Grant Accessibility access to Desktop Collections first.")
        }
        return try AXUIElement.waitingLonger {
            let opensMissionControl = missionControlGroup(waitUpTo: 0.05) == nil
            if opensMissionControl {
                try toggleMissionControl()
            }
            Thread.sleep(forTimeInterval: missionControlWaitTime)
            guard missionControlGroup(waitUpTo: 2) != nil else {
                if opensMissionControl {
                    try? toggleMissionControl()
                }
                throw HammerspoonSpacesError.missionControlUnavailable("Unable to get Mission Control data from the Dock.")
            }
            defer {
                if close {
                    try? closeMissionControl()
                }
            }
            return try work()
        }
    }

    func dataMissionControlAXUIElementData(closeAfterCapture: Bool = true) throws -> MissionControlAXNode {
        try withMissionControl(close: closeAfterCapture) {
            guard let group = missionControlGroup(waitUpTo: 2) else {
                throw HammerspoonSpacesError.missionControlUnavailable("Unable to get Mission Control data from the Dock.")
            }
            return buildAXTree(from: group, depthLimit: 8)
        }
    }

    func missionControlSpaceNames(closeMissionControl closeMC: Bool = true) throws -> [String: [SpaceID: String]] {
        try withMissionControl(close: closeMC) {
            var results: [String: [SpaceID: String]] = [:]
            for screen in NSScreen.screens {
                guard let uuid = screen.displayUUIDString,
                      let displayID = screen.displayID else {
                    continue
                }

                let spaces = try spacesForScreen(.uuid(uuid))
                let children = try spaceButtons(displayID: displayID)
                var mapping: [SpaceID: String] = [:]
                for (index, spaceID) in spaces.enumerated() where children.indices.contains(index) {
                    mapping[spaceID] = children[index].string(kAXDescriptionAttribute) ?? "Space \(spaceID)"
                }
                results[uuid] = mapping
            }
            return results
        }
    }

    func addSpaceToScreen(_ screen: SpaceScreenSpecifier = .main, closeMissionControl closeMC: Bool = true) throws {
        let displayID = try directDisplayID(for: screen)
        try withMissionControl(close: closeMC) {
            let addButton = try findSpacesSubgroup(targetIdentifier: "mc.spaces.add", displayID: displayID)
            try press(addButton, kAXPressAction, purpose: "Add Space")
        }
    }

    func gotoSpace(_ spaceID: SpaceID) throws {
        let screenUUID = try spaceDisplay(spaceID)
        let displayID = try directDisplayID(for: .uuid(screenUUID))
        let index = try spaceIndex(spaceID, screenUUID: screenUUID)
        do {
            // Choosing a Space closes Mission Control.
            try withMissionControl(close: false) {
                try press(spaceButton(at: index, displayID: displayID), kAXPressAction, purpose: "Go To Space")
            }
        } catch {
            try? closeMissionControl()
            throw error
        }
    }

    func removeSpace(_ spaceID: SpaceID, closeMissionControl closeMC: Bool = true) throws {
        let screenUUID = try spaceDisplay(spaceID)
        let displayID = try directDisplayID(for: .uuid(screenUUID))
        let spaces = try spacesForScreen(.uuid(screenUUID))
        let kind = try spaceType(spaceID)

        if kind == .user {
            let userSpaceCount = try spaces.filter { try spaceType($0) == .user }.count
            guard userSpaceCount > 1 else {
                throw HammerspoonSpacesError.missionControlUnavailable("Cannot remove the only user space on a screen.")
            }
            guard try activeSpaceOnScreen(.uuid(screenUUID)) != spaceID else {
                throw HammerspoonSpacesError.missionControlUnavailable("Cannot remove the currently active user space.")
            }
        }

        let index = try spaceIndex(spaceID, screenUUID: screenUUID)
        try withMissionControl(close: closeMC) {
            try press(spaceButton(at: index, displayID: displayID), "AXRemoveDesktop", purpose: "Remove Space")
        }
    }

    private func spaceIndex(_ spaceID: SpaceID, screenUUID: String) throws -> Int {
        guard let index = try spacesForScreen(.uuid(screenUUID)).firstIndex(of: spaceID) else {
            throw HammerspoonSpacesError.spaceNotFound(spaceID)
        }
        return index
    }

    private func spaceButtons(displayID: CGDirectDisplayID) throws -> [AXUIElement] {
        axChildren(of: try findSpacesSubgroup(targetIdentifier: "mc.spaces.list", displayID: displayID))
    }

    private func spaceButton(at index: Int, displayID: CGDirectDisplayID) throws -> AXUIElement {
        let buttons = try spaceButtons(displayID: displayID)
        guard buttons.indices.contains(index) else {
            throw HammerspoonSpacesError.missionControlUnavailable("Mission Control did not expose a button for this Space.")
        }
        return buttons[index]
    }

    /// The Dock answers late while it animates but still acts, so only a clear refusal is an error.
    private func press(_ button: AXUIElement, _ action: String, purpose: String) throws {
        let result = AXUIElementPerformAction(button, action as CFString)
        guard result == .success || result == .cannotComplete else {
            throw HammerspoonSpacesError.accessibilityActionFailed(purpose, result)
        }
    }

    private func coreDockSendNotification(_ notification: String) throws {
        guard let coreDockSendNotification = symbols.coreDockSendNotification else {
            throw HammerspoonSpacesError.coreDockUnavailable
        }
        _ = coreDockSendNotification(notification as CFString, 0)
    }

    private func managedDisplayIdentifier(for screen: SpaceScreenSpecifier) throws -> String {
        let uuid = try screenUUID(for: screen)
        return screensHaveSeparateSpaces() ? uuid : "Main"
    }

    private func normalizedDisplayIdentifier(_ identifier: String) -> String {
        if identifier == "Main",
           let uuid = NSScreen.main?.displayUUIDString {
            return uuid
        }
        return identifier
    }

    private func screenUUID(for screen: SpaceScreenSpecifier) throws -> String {
        switch screen {
        case .main:
            guard let uuid = NSScreen.main?.displayUUIDString else {
                throw HammerspoonSpacesError.invalidScreen("main")
            }
            return uuid
        case .primary:
            guard let uuid = NSScreen.screens.first?.displayUUIDString else {
                throw HammerspoonSpacesError.invalidScreen("primary")
            }
            return uuid
        case .uuid(let uuid):
            return uuid
        case .displayID(let displayID):
            guard let uuid = Self.uuidString(for: displayID) else {
                throw HammerspoonSpacesError.invalidScreen(String(displayID))
            }
            return uuid
        case .screen(let screen):
            guard let uuid = screen.displayUUIDString else {
                throw HammerspoonSpacesError.invalidScreen(screen.localizedName)
            }
            return uuid
        }
    }

    private func directDisplayID(for screen: SpaceScreenSpecifier) throws -> CGDirectDisplayID {
        switch screen {
        case .main:
            guard let displayID = NSScreen.main?.displayID else {
                throw HammerspoonSpacesError.invalidScreen("main")
            }
            return displayID
        case .primary:
            guard let displayID = NSScreen.screens.first?.displayID else {
                throw HammerspoonSpacesError.invalidScreen("primary")
            }
            return displayID
        case .displayID(let displayID):
            return displayID
        case .screen(let screen):
            guard let displayID = screen.displayID else {
                throw HammerspoonSpacesError.invalidScreen(screen.localizedName)
            }
            return displayID
        case .uuid(let uuid):
            guard let screen = NSScreen.screens.first(where: { $0.displayUUIDString == uuid }),
                  let displayID = screen.displayID else {
                throw HammerspoonSpacesError.invalidScreen(uuid)
            }
            return displayID
        }
    }

    private func dockApplicationElement() -> AXUIElement? {
        guard let dock = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.dock" }) else {
            return nil
        }
        return AXUIElementCreateApplication(dock.processIdentifier)
    }

    private func missionControlGroup(waitUpTo timeout: TimeInterval) -> AXUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let dockElement = dockApplicationElement() {
                for child in axChildren(of: dockElement) {
                    if child.string(kAXIdentifierAttribute) == "mc" {
                        return child
                    }
                }
            }
            Thread.sleep(forTimeInterval: 0.03)
        } while Date() < deadline
        return nil
    }

    private func findSpacesSubgroup(targetIdentifier: String, displayID: CGDirectDisplayID) throws -> AXUIElement {
        guard let missionControlGroup = missionControlGroup(waitUpTo: 2) else {
            throw HammerspoonSpacesError.missionControlUnavailable("Unable to get Mission Control data from the Dock.")
        }

        guard let display = axChildren(of: missionControlGroup).first(where: {
            $0.string(kAXIdentifierAttribute) == "mc.display" && $0.integer("AXDisplayID") == Int(displayID)
        }) else {
            throw HammerspoonSpacesError.missionControlUnavailable("No Mission Control display with ID \(displayID) found.")
        }

        guard let spacesGroup = axChildren(of: display).first(where: { $0.string(kAXIdentifierAttribute) == "mc.spaces" }) else {
            throw HammerspoonSpacesError.missionControlUnavailable("Unable to locate mc.spaces group for display \(displayID).")
        }

        guard let target = axChildren(of: spacesGroup).first(where: { $0.string(kAXIdentifierAttribute) == targetIdentifier }) else {
            throw HammerspoonSpacesError.missionControlUnavailable("Unable to find \(targetIdentifier) for display \(displayID).")
        }

        return target
    }

    private func buildAXTree(from element: AXUIElement, depthLimit: Int) -> MissionControlAXNode {
        let children = depthLimit > 0 ? axChildren(of: element).map { buildAXTree(from: $0, depthLimit: depthLimit - 1) } : []
        return MissionControlAXNode(
            role: element.string(kAXRoleAttribute),
            subrole: element.string(kAXSubroleAttribute),
            identifier: element.string(kAXIdentifierAttribute),
            description: element.string(kAXDescriptionAttribute),
            displayID: element.integer("AXDisplayID"),
            children: children
        )
    }

    private func axChildren(of element: AXUIElement) -> [AXUIElement] {
        element.elements(kAXChildrenAttribute) ?? []
    }

    private static func spaceID(from value: Any?) -> SpaceID? {
        if let number = value as? NSNumber {
            return number.uint64Value
        }
        if let int = value as? Int {
            return SpaceID(int)
        }
        if let uint64 = value as? UInt64 {
            return uint64
        }
        return nil
    }

    private static func windowID(from value: Any?) -> WindowID? {
        if let number = value as? NSNumber {
            return number.uint32Value
        }
        if let int = value as? Int {
            return WindowID(int)
        }
        if let uint32 = value as? UInt32 {
            return uint32
        }
        return nil
    }

    private static func int32(from value: Any?) -> Int32? {
        if let number = value as? NSNumber {
            return number.int32Value
        }
        if let int = value as? Int {
            return Int32(int)
        }
        if let int32 = value as? Int32 {
            return int32
        }
        return nil
    }

    private static func uuidString(for displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let value = CFUUIDCreateString(nil, uuid) else {
            return nil
        }
        return value as String
    }

    private static var isMacOSSonoma145OrNewer: Bool {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if version.majorVersion > 14 {
            return true
        }
        return version.majorVersion == 14 && version.minorVersion >= 5
    }
}

private final class SkyLightSymbols {
    typealias SLSMainConnectionIDFn = @convention(c) () -> Int32
    typealias CoreDockSendNotificationFn = @convention(c) (CFString, Int32) -> CGError
    typealias SLSCopyManagedDisplaySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?
    typealias SLSSpaceGetTypeFn = @convention(c) (Int32, UInt64) -> Int32
    typealias SLSCopyWindowsWithOptionsAndTagsFn = @convention(c) (Int32, UInt32, CFArray, UInt32, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>) -> Unmanaged<CFArray>?
    typealias SLSMoveWindowsToManagedSpaceFn = @convention(c) (Int32, CFArray, UInt64) -> Void
    typealias SLSCopySpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    typealias SLSSpaceSetCompatIDFn = @convention(c) (Int32, UInt64, Int32) -> CGError
    typealias SLSSetWindowListWorkspaceFn = @convention(c) (Int32, UnsafeMutablePointer<UInt32>, Int32, Int32) -> CGError
    typealias SLSGetActiveSpaceFn = @convention(c) (Int32) -> UInt64

    let handle: UnsafeMutableRawPointer?
    let connectionID: Int32
    let coreDockSendNotification: CoreDockSendNotificationFn?
    let copyManagedDisplaySpaces: SLSCopyManagedDisplaySpacesFn?
    let spaceGetType: SLSSpaceGetTypeFn?
    let copyWindowsWithOptionsAndTags: SLSCopyWindowsWithOptionsAndTagsFn?
    let moveWindowsToManagedSpace: SLSMoveWindowsToManagedSpaceFn?
    let copySpacesForWindows: SLSCopySpacesForWindowsFn?
    let spaceSetCompatID: SLSSpaceSetCompatIDFn?
    let setWindowListWorkspace: SLSSetWindowListWorkspaceFn?
    let getActiveSpace: SLSGetActiveSpaceFn?

    init() {
        handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        let mainConnectionID: SLSMainConnectionIDFn? = Self.load("SLSMainConnectionID", handle: handle)
        connectionID = mainConnectionID?() ?? 0
        coreDockSendNotification = Self.load("CoreDockSendNotification", handle: handle)
        copyManagedDisplaySpaces = Self.load("SLSCopyManagedDisplaySpaces", handle: handle)
        spaceGetType = Self.load("SLSSpaceGetType", handle: handle)
        copyWindowsWithOptionsAndTags = Self.load("SLSCopyWindowsWithOptionsAndTags", handle: handle)
        moveWindowsToManagedSpace = Self.load("SLSMoveWindowsToManagedSpace", handle: handle)
        copySpacesForWindows = Self.load("SLSCopySpacesForWindows", handle: handle)
        spaceSetCompatID = Self.load("SLSSpaceSetCompatID", handle: handle)
        setWindowListWorkspace = Self.load("SLSSetWindowListWorkspace", handle: handle)
        getActiveSpace = Self.load("SLSGetActiveSpace", handle: handle)
    }

    static func load<T>(_ name: String, handle: UnsafeMutableRawPointer? = nil) -> T? {
        guard let symbol = dlsym(handle, name) ?? dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else {
            return nil
        }
        return unsafeBitCast(symbol, to: T.self)
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (deviceDescription[key] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    var displayUUIDString: String? {
        guard let displayID else {
            return nil
        }
        return HammerspoonSpaces.uuidStringForScreen(displayID)
    }
}

private extension HammerspoonSpaces {
    static func uuidStringForScreen(_ displayID: CGDirectDisplayID) -> String? {
        uuidString(for: displayID)
    }
}

/// The shortcuts of macOS itself, for example for its screenshots and desktops, with the numbers that macOS
/// uses for them. They live in the window server and in the settings, which it reads at every login.
struct SystemShortcuts: SystemShortcutStore {
    private typealias IsEnabledFn = @convention(c) (Int32) -> Bool
    private typealias SetEnabledFn = @convention(c) (Int32, Bool) -> CGError
    private typealias GetValueFn = @convention(c) (
        Int32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>
    ) -> CGError
    private typealias SetValueFn = @convention(c) (Int32, UInt16, UInt16, UInt32) -> CGError

    private static let isEnabled: IsEnabledFn? = SkyLightSymbols.load("CGSIsSymbolicHotKeyEnabled")
    private static let setEnabled: SetEnabledFn? = SkyLightSymbols.load("CGSSetSymbolicHotKeyEnabled")
    private static let getValue: GetValueFn? = SkyLightSymbols.load("CGSGetSymbolicHotKeyValue")
    private static let setValue: SetValueFn? = SkyLightSymbols.load("CGSSetSymbolicHotKeyValue")
    private static let domain = "com.apple.symbolichotkeys" as CFString
    private static let key = "AppleSymbolicHotKeys" as CFString

    func shortcut(_ id: Int) -> SystemShortcut? {
        guard let isEnabled = Self.isEnabled, let getValue = Self.getValue else {
            return SystemShortcut(stored: stored[String(id)])
        }
        var character: UInt16 = 0
        var keyCode: UInt16 = 0
        var modifiers: UInt32 = 0
        guard isEnabled(Int32(id)), getValue(Int32(id), &character, &keyCode, &modifiers) == .success else {
            return nil
        }
        return SystemShortcut(keyCode: keyCode, modifiers: UInt64(modifiers))
    }

    func turnOn(_ shortcuts: [Int: SystemShortcut]) {
        // Tests and tools leave this Mac as it is.
        guard AppPaths.overrideDirectory == nil else {
            return
        }
        var stored = stored
        for (id, shortcut) in shortcuts {
            _ = Self.setValue?(Int32(id), SystemShortcut.noCharacter, shortcut.keyCode, UInt32(shortcut.modifiers))
            _ = Self.setEnabled?(Int32(id), true)
            stored[String(id)] = shortcut.stored
        }
        CFPreferencesSetAppValue(Self.key, stored as CFDictionary, Self.domain)
        CFPreferencesAppSynchronize(Self.domain)
    }

    private var stored: [String: Any] {
        CFPreferencesCopyAppValue(Self.key, Self.domain) as? [String: Any] ?? [:]
    }
}
