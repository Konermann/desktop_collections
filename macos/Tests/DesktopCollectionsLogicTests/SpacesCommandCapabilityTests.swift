import Foundation

func testSpacesPublicDiagnosticsRemainAvailableWithoutPrivateSymbols() throws {
    let capability = SpacesCommandCapabilityCatalog.capability(
        for: .screensHaveSeparateSpaces,
        api: .unavailable,
        accessibilityTrusted: false,
        macOSMajorVersion: 26
    )
    try expect(capability.reliability == .available, "public diagnostics should remain available")
}

func testSpacesPrivateReadsAreDisabledWhenSymbolsAreMissing() throws {
    let capability = SpacesCommandCapabilityCatalog.capability(
        for: .windowsForSpace,
        api: .unavailable,
        accessibilityTrusted: true,
        macOSMajorVersion: 26
    )
    try expect(capability.reliability == .unavailable, "missing window symbols should disable the command")
    try expect(!capability.isEnabled, "unavailable commands should not be clickable")
}

func testSpacesWindowMovementIsMarkedAsKnownIssue() throws {
    let api = SpacesAPICapabilities(
        managedSpaces: true,
        focusedSpace: true,
        windowListing: true,
        windowSpaces: true,
        windowMovement: true,
        dockNotifications: true
    )
    let capability = SpacesCommandCapabilityCatalog.capability(
        for: .moveWindowToSpace,
        api: api,
        accessibilityTrusted: true,
        macOSMajorVersion: 26
    )
    try expect(capability.reliability == .knownIssue, "native movement should be visibly marked unreliable")
    try expect(capability.isEnabled, "known-issue diagnostics should remain testable")
}

func testSpacesMissionControlAndLaunchpadAvailability() throws {
    let api = SpacesAPICapabilities(
        managedSpaces: true,
        focusedSpace: true,
        windowListing: true,
        windowSpaces: true,
        windowMovement: true,
        dockNotifications: true
    )
    let missionControl = SpacesCommandCapabilityCatalog.capability(
        for: .addSpaceToScreen,
        api: api,
        accessibilityTrusted: false,
        macOSMajorVersion: 26
    )
    let launchpad = SpacesCommandCapabilityCatalog.capability(
        for: .toggleLaunchPad,
        api: api,
        accessibilityTrusted: true,
        macOSMajorVersion: 26
    )
    try expect(missionControl.reliability == .unavailable, "AX commands should require Accessibility")
    try expect(launchpad.reliability == .unavailable, "Launchpad should be disabled on macOS 26")
}
