import Foundation

func testSettingsForgetSwitcherApplicationRemovesEveryReference() throws {
    let firstID = UUID()
    let secondID = UUID()
    let target = known("local.parall.retired", "Retired App")
    let retained = known("com.example.kept", "Kept App")
    let service = SettingsService()
    service.current = AppSettings(
        selectedConfigurationID: firstID,
        configurations: [
            DesktopConfiguration(
                id: firstID,
                name: "One",
                assignments: [:],
                preferredBrowser: LinkBrowserReference(id: target.id, name: target.name, bundlePath: nil),
                preferredCodeEditor: RoutedApplicationReference(id: target.id, name: target.name, bundlePath: nil)
            ),
            DesktopConfiguration(id: secondID, name: "Two", assignments: [:])
        ]
    )
    service.current.switcherCollectionApps = [
        "__every__": [target, retained],
        firstID.uuidString: [target]
    ]
    service.current.switcherWindowPerCollectionApps = [target, retained]
    service.current.switcherAllDesktopsApps = [target, retained]
    service.current.switcherBlocklist = [
        SwitcherBlockedApp(id: target.id, name: target.name),
        SwitcherBlockedApp(id: retained.id, name: retained.name)
    ]
    service.current.switcherAppDisplayNames = [target.id: "Old Alias", retained.id: "Kept Alias"]
    service.current.linkRoutingFallbackBrowser = LinkBrowserReference(
        id: "browser.fallback",
        name: "Fallback",
        bundlePath: target.id
    )
    for scheme in ["vscode", "cursor"] {
        service.current.setPreviousEditor(
            RoutedApplicationReference(id: "editor.fallback", name: "Fallback Editor", bundlePath: target.id),
            for: scheme
        )
    }
    service.current.appLinkTargets = [
        AppLinkTarget(
            id: UUID(),
            application: RoutedApplicationReference(id: target.id, name: target.name, bundlePath: nil)
        )
    ]

    let result = service.forgetSwitcherApplication(id: target.id)

    try expect(result.collectionAssignments == 2, "forget should remove every collection membership")
    try expect(result.windowPolicies == 1, "forget should remove the window-per-collection policy")
    try expect(result.allDesktopsPolicies == 1, "forget should remove the All Desktops policy")
    try expect(result.hiddenEntries == 1, "forget should remove the hidden-app entry")
    try expect(result.displayNames == 1, "forget should remove the custom app name")
    try expect(result.browserOverrides == 2, "forget should clear exact and bundle-path browser overrides")
    try expect(result.codeEditorOverrides == 3, "forget should clear exact and bundle-path editor overrides")
    try expect(result.appLinkTargets == 1, "forget should clear application-link targets")
    try expect(
        (service.current.switcherCollectionApps ?? [:]).values.joined().allSatisfy { $0.id != target.id },
        "forgotten app must not remain in any collection"
    )
    try expect(
        (service.current.switcherWindowPerCollectionApps ?? []).contains(retained),
        "forget must preserve unrelated window policies"
    )
    try expect(
        (service.current.switcherAllDesktopsApps ?? []).contains(retained),
        "forget must preserve unrelated All Desktops policies"
    )
    try expect(
        (service.current.switcherBlocklist ?? []).contains { $0.id == retained.id },
        "forget must preserve unrelated hidden apps"
    )
    try expect(service.current.switcherAppDisplayNames?[retained.id] == "Kept Alias", "forget must preserve unrelated aliases")
    try expect(service.current.configurations[0].preferredBrowser == nil, "forget should clear collection browser overrides")
    try expect(service.current.linkRoutingFallbackBrowser == nil, "forget should clear the global browser override")
    try expect(service.current.configurations[0].preferredCodeEditor == nil, "forget should clear collection editor overrides")
    try expect(service.current.previousEditors.isEmpty, "forget should clear the previous editors")
    try expect(service.current.codeLinkRoutingPreviousEditors == nil, "no empty list should stay in the file")
    try expect(service.current.appLinkTargets == nil, "forget should clear app-link targets")
}
