import AppKit
import CoreGraphics
import Foundation

final class SpaceService {
    let spacesAPI = HammerspoonSpaces()
    let fullscreenSpaceStore = FullscreenSpaceOriginStore()
    var displays: [DisplayInfo] = []
    var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]] = [:]
    var managedDisplayIDByDisplayID: [String: String] = [:]

    func reloadDisplays() {
        displays = NSScreen.screens.enumerated().map { index, screen in
            let fallbackName = "Display \(index + 1)"
            let name = screen.localizedName.isEmpty ? fallbackName : screen.localizedName
            return DisplayInfo(
                id: Self.displayID(for: screen, fallbackIndex: index),
                name: name,
                frame: screen.frame,
                isBuiltIn: Self.screenCGDisplayID(screen).map { CGDisplayIsBuiltin($0) != 0 } ?? false
            )
        }
    }

    /// Returns whether the desktops changed. macOS reorders them in Mission Control and, unless
    /// "Automatically rearrange Spaces" is off, on its own.
    @discardableResult
    func refreshDesktopSpaceMap() throws -> Bool {
        guard !displays.isEmpty else {
            return false
        }

        let managedDisplays = try spacesAPI.managedDisplaySpaces()
        observeManagedDisplays(managedDisplays)
        let screensHaveSeparateSpaces = spacesAPI.screensHaveSeparateSpaces()
        var targets: [NativeDesktopSpaceMapTarget] = []
        for (displayIndex, display) in displays.enumerated() {
            guard screensHaveSeparateSpaces || displayIndex == 0 else {
                continue
            }
            guard let rawManagedIdentifier = rawManagedDisplayIdentifier(
                for: display,
                displayIndex: displayIndex,
                screensHaveSeparateSpaces: screensHaveSeparateSpaces
            ) else {
                throw NativeDesktopSpaceMapBuilder.BuildError.unresolvedManagedDisplayIdentifier(
                    displayID: display.id
                )
            }
            targets.append(NativeDesktopSpaceMapTarget(
                displayID: display.id,
                managedDisplayIdentifier: rawManagedIdentifier,
                normalizedManagedDisplayIdentifier: normalizedManagedDisplayIdentifier(rawManagedIdentifier)
            ))
        }

        let cache = try NativeDesktopSpaceMapBuilder.make(
            managedDisplays: managedDisplays,
            targets: targets,
            displayIdentifier: { $0.displayIdentifier },
            spaces: { $0.spaces },
            spaceID: { $0.id },
            isUserSpace: { $0.kind == .user }
        )
        guard desktopSpaceIDByDisplayID != cache.desktopSpaceIDByDisplayID ||
                managedDisplayIDByDisplayID != cache.managedDisplayIDByDisplayID else {
            return false
        }
        desktopSpaceIDByDisplayID = cache.desktopSpaceIDByDisplayID
        managedDisplayIDByDisplayID = cache.managedDisplayIDByDisplayID
        return true
    }

    /// The number of the desktop on each display. A full-screen app counts as the desktop it came from.
    func visibleDesktopNumbers() -> [String: Int] {
        guard let activeSpaces = try? spacesAPI.activeSpaces() else {
            return [:]
        }
        return desktopSpaceIDByDisplayID.reduce(into: [:]) { numbers, desktops in
            guard let managedDisplayID = managedDisplayIDByDisplayID[desktops.key],
                  let activeSpaceID = activeSpaces[managedDisplayID] else {
                return
            }
            let desktopID = fullscreenSpaceStore.originUserSpace(forFullscreenSpaceID: activeSpaceID) ?? activeSpaceID
            numbers[desktops.key] = desktops.value.first { $0.value == desktopID }?.key
        }
    }

    /// The display with the keyboard focus, which is where the user clicked last.
    func focusedDisplayID() -> String? {
        guard spacesAPI.screensHaveSeparateSpaces() else {
            return displays.first?.id
        }
        return NSScreen.main.map { Self.displayID(for: $0, fallbackIndex: 0) }
    }

    func observeManagedDisplays(_ managedDisplays: [ManagedDisplaySpaces]) {
        let descriptors = managedDisplays.map { display in
            ManagedDisplaySpaceDescriptor(
                displayIdentifier: display.displayIdentifier,
                currentSpaceID: display.currentSpaceID,
                spaces: display.spaces.map { space in
                    ManagedSpaceDescriptor(
                        id: space.id,
                        isUserSpace: space.kind == .user,
                        isFullscreenSpace: space.kind == .fullscreen
                    )
                }
            )
        }
        fullscreenSpaceStore.observeManagedDisplays(descriptors)
    }

    func nativeSpaceOrderedDisplays() -> [DisplayInfo] {
        guard spacesAPI.screensHaveSeparateSpaces(),
              let managedDisplays = try? spacesAPI.managedDisplaySpaces() else {
            return displays
        }

        var managedIdentifierByDisplayID: [String: String] = [:]
        for (displayIndex, display) in displays.enumerated() {
            if let identifier = rawManagedDisplayIdentifier(for: display, displayIndex: displayIndex) {
                managedIdentifierByDisplayID[display.id] = identifier
            }
        }
        let orderedDisplays = NativeDesktopOrder.displays(
            displays,
            managedIdentifierByDisplayID: managedIdentifierByDisplayID,
            orderedManagedIdentifiers: managedDisplays.map(\.displayIdentifier)
        )
        if orderedDisplays.map(\.id) != displays.map(\.id) {
            desktopCollectionsDebugLog(
                "native desktop display order=\(orderedDisplays.map(\.id).joined(separator: ",")) screen order=\(displays.map(\.id).joined(separator: ","))",
                category: "Spaces"
            )
        }
        return orderedDisplays
    }

    func rawManagedDisplayIdentifier(for display: DisplayInfo, displayIndex: Int) -> String? {
        rawManagedDisplayIdentifier(
            for: display,
            displayIndex: displayIndex,
            screensHaveSeparateSpaces: spacesAPI.screensHaveSeparateSpaces()
        )
    }

    private func rawManagedDisplayIdentifier(
        for display: DisplayInfo,
        displayIndex: Int,
        screensHaveSeparateSpaces: Bool
    ) -> String? {
        if !screensHaveSeparateSpaces {
            return displayIndex == 0 ? "Main" : nil
        }

        guard let directDisplayID = CGDirectDisplayID(display.id),
              let uuid = Self.displayUUIDString(for: directDisplayID) else {
            return nil
        }
        return uuid
    }

    func normalizedManagedDisplayIdentifier(_ identifier: String) -> String {
        if identifier == "Main",
           let screen = NSScreen.main,
           let displayID = Self.screenCGDisplayID(screen),
           let uuid = Self.displayUUIDString(for: displayID) {
            return uuid
        }
        return identifier
    }

    static func displayID(for screen: NSScreen, fallbackIndex: Int) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let number = screen.deviceDescription[key] as? NSNumber {
            return number.stringValue
        }
        return "display-\(fallbackIndex + 1)"
    }

    static func screenCGDisplayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(number.uint32Value)
    }

    static func displayUUIDString(for displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return nil
        }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
