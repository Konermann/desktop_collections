import Foundation

func testInitialBlankTabCleanupDecisions() throws {
    let exampleURL = URL(string: "https://example.org/docs")!

    try expect(
        BrowserInitialTabCleanupPolicy.decision(
            tabs: [],
            initialTabTitle: "New Tab",
            deliveredURLs: [exampleURL]
        ) == .waitForDeliveredTab,
        "empty tab discovery should keep waiting for browser chrome to populate"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.decision(
            tabs: [BrowserTabDescriptor(index: 0, title: "Neuer Tab", isSelected: true, hasCloseButton: true)],
            initialTabTitle: "Neuer Tab",
            deliveredURLs: [exampleURL]
        ) == .waitForDeliveredTab,
        "a single untouched New Tab should wait for the delivered link tab to appear"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.decision(
            tabs: [BrowserTabDescriptor(index: 0, title: "Example Docs", isSelected: true, hasCloseButton: true)],
            initialTabTitle: "New Tab",
            deliveredURLs: [exampleURL]
        ) == .keepAllTabs,
        "a single tab already replaced by the destination page must be kept untouched"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.decision(
            tabs: [
                BrowserTabDescriptor(index: 0, title: "New Tab", isSelected: false, hasCloseButton: true),
                BrowserTabDescriptor(index: 1, title: "Example Docs", isSelected: true, hasCloseButton: true)
            ],
            initialTabTitle: "New Tab",
            deliveredURLs: [exampleURL]
        ) == .closeTab(index: 0, isSelected: false, viaCloseButton: true),
        "an unselected initial New Tab alongside the active link tab should be closed via its close button"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.decision(
            tabs: [
                BrowserTabDescriptor(index: 0, title: "Neuer Tab", isSelected: false, hasCloseButton: false),
                BrowserTabDescriptor(index: 1, title: "Example Docs", isSelected: true, hasCloseButton: true)
            ],
            initialTabTitle: "Neuer Tab",
            deliveredURLs: [exampleURL]
        ) == .closeTab(index: 0, isSelected: false, viaCloseButton: false),
        "an unselected initial blank tab without a visible close button should request fallback close"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.decision(
            tabs: [
                BrowserTabDescriptor(index: 0, title: "My Custom Speed Dial", isSelected: false, hasCloseButton: true),
                BrowserTabDescriptor(index: 1, title: "Example Docs", isSelected: true, hasCloseButton: true)
            ],
            initialTabTitle: "My Custom Speed Dial",
            deliveredURLs: [exampleURL]
        ) == .closeTab(index: 0, isSelected: false, viaCloseButton: true),
        "a custom new-tab page captured before URL delivery should still be cleaned up"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.decision(
            tabs: [
                BrowserTabDescriptor(index: 0, title: "example.org", isSelected: false, hasCloseButton: true),
                BrowserTabDescriptor(index: 1, title: "Example Docs", isSelected: true, hasCloseButton: true)
            ],
            initialTabTitle: "example.org",
            deliveredURLs: [exampleURL]
        ) == .keepAllTabs,
        "a captured initial title matching the delivered URL host must not be closed"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.decision(
            tabs: [
                BrowserTabDescriptor(index: 0, title: "New Tab", isSelected: true, hasCloseButton: true),
                BrowserTabDescriptor(index: 1, title: "Google", isSelected: false, hasCloseButton: true)
            ],
            initialTabTitle: "New Tab",
            deliveredURLs: [exampleURL]
        ) == .closeTab(index: 0, isSelected: true, viaCloseButton: true),
        "a selected initial New Tab alongside a background-opened link tab should be closed so the link tab becomes active"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.decision(
            tabs: [
                BrowserTabDescriptor(index: 0, title: "GitHub Dashboard", isSelected: false, hasCloseButton: true),
                BrowserTabDescriptor(index: 1, title: "Example Docs", isSelected: true, hasCloseButton: true)
            ],
            initialTabTitle: "New Tab",
            deliveredURLs: [exampleURL]
        ) == .keepAllTabs,
        "a non-blank user tab must never be closed"
    )
}

func testInitialBlankTabCloseButtonAndMenuMatching() throws {
    try expect(
        BrowserInitialTabCleanupPolicy.isCloseTabButton(
            title: nil,
            description: nil,
            subrole: "AXCloseButton",
            isOnlyButtonInTab: false
        ),
        "AXCloseButton subrole should match directly"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.isCloseTabButton(
            title: nil,
            description: "Tab schließen",
            subrole: nil,
            isOnlyButtonInTab: true
        ),
        "localized German Close Tab button description should match"
    )
    try expect(
        !BrowserInitialTabCleanupPolicy.isCloseTabButton(
            title: nil,
            description: "Mute tab",
            subrole: nil,
            isOnlyButtonInTab: true
        ),
        "audio mute buttons inside a tab must never be treated as a close button"
    )
    try expect(
        BrowserInitialTabCleanupPolicy.isCloseTabMenuItem(
            title: "Tab schließen",
            commandChar: "W",
            commandModifiers: ApplicationMenuCommandPolicy.menuNoModifiers,
            enabled: true
        ),
        "Cmd+W Close Tab menu item should match"
    )
    try expect(
        !BrowserInitialTabCleanupPolicy.isCloseTabMenuItem(
            title: "Close Window",
            commandChar: "W",
            commandModifiers: ApplicationMenuCommandPolicy.menuShiftModifier,
            enabled: true
        ),
        "Cmd+Shift+W Close Window must never match Close Tab"
    )
    try expect(
        !BrowserInitialTabCleanupPolicy.isCloseTabMenuItem(
            title: "Close All Tabs",
            commandChar: nil,
            commandModifiers: nil,
            enabled: true
        ),
        "Close All Tabs must never match Close Tab"
    )
}
