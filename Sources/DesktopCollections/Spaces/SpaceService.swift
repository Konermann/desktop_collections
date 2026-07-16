import AppKit
import CoreGraphics
import Foundation

final class SpaceService {
    let spacesAPI = HammerspoonSpaces()
    var displays: [DisplayInfo] = []
    var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]] = [:]
    var managedDisplayIDByDisplayID: [String: String] = [:]

    func reloadDisplays() {
        displays = NSScreen.screens.enumerated().map { index, screen in
            let fallbackName = "Display \(index + 1)"
            let name = screen.localizedName.isEmpty ? fallbackName : screen.localizedName
            return DisplayInfo(id: Self.displayID(for: screen, fallbackIndex: index), name: name, frame: screen.frame)
        }
    }

    func refreshDesktopSpaceCache(settings: AppSettings) throws {
        desktopSpaceIDByDisplayID.removeAll()
        managedDisplayIDByDisplayID.removeAll()

        guard !displays.isEmpty else {
            return
        }

        let managedDisplays = try spacesAPI.managedDisplaySpaces()
        let collectionCount = max(
            settings.configurations.count,
            SettingsStore.defaultCollectionCount(displays: displays),
            1
        )

        for (displayIndex, display) in displays.enumerated() {
            guard let rawManagedIdentifier = rawManagedDisplayIdentifier(for: display, displayIndex: displayIndex),
                  let nativeDisplayIndex = managedDisplays.firstIndex(where: {
                      $0.displayIdentifier == rawManagedIdentifier
                  }) else {
                continue
            }

            let managedDisplay = managedDisplays[nativeDisplayIndex]
            managedDisplayIDByDisplayID[display.id] = normalizedManagedDisplayIdentifier(rawManagedIdentifier)
            let userSpaces = managedDisplay.spaces.filter { $0.kind == .user }
            desktopSpaceIDByDisplayID[display.id] = Dictionary(uniqueKeysWithValues: userSpaces.enumerated().map { spaceIndex, space in
                let desktopNumber = SettingsStore.defaultDesktopNumber(
                    displayIndex: nativeDisplayIndex,
                    collectionIndex: spaceIndex,
                    collectionCount: collectionCount
                )
                return (desktopNumber, space.id)
            })
        }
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
        if !spacesAPI.screensHaveSeparateSpaces() {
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
