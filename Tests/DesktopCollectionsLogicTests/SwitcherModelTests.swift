import AppKit
import Foundation

func testSwitcherRowsHiddenMode() throws {
    let rows = makeRows(mode: .hidden)
    try expect(rows.count == 2, "hidden mode should only render collection rows")
    try expect(itemNames(rows[0]) == ["Alpha", "Unknown"], "collection 1 should show assigned and unknown apps")
    try expect(itemNames(rows[1]) == ["Beta"], "collection 2 should show its assigned app")
}

func testSwitcherHiddenModeKeepsEverywhereSearchItems() throws {
    let model = makeModel(mode: .hidden)

    try expect(model.rows.count == 2, "hidden mode should not render the Everywhere row")
    try expect(model.everywhereItems.map(\.name) == ["Shared"], "hidden Everywhere apps should remain searchable")
}

func testSwitcherSearchOnlyAppsStayOutOfNormalRows() throws {
    let context = switcherBuilderContext()
    let model = makeModel(
        mode: .separateTopRow,
        collectionApps: [
            context.configurations[0].id.uuidString: [known("alpha", "Alpha")],
            "__search__": [known("search", "Search App")]
        ],
        runningItems: [
            runningItem(id: "alpha", name: "Alpha"),
            runningItem(id: "search", name: "Search App")
        ]
    )

    try expect(
        model.rows.allSatisfy { row in !row.items.contains(where: { $0.id == "search" }) },
        "Search Only apps should not appear in normal collection or Quick Access rows"
    )
    try expect(model.searchOnlyItems.map(\.name) == ["Search App"], "the model should retain Search Only apps for typed search")
    try expect(model.searchOnlyItems[0].collectionRole == .searchOnly, "Search Only apps should keep their visual role")
}

func testSwitcherSearchOnlyAppsRetainAllDesktopsMarker() throws {
    let model = makeModel(
        mode: .hidden,
        collectionApps: ["__search__": [known("search", "Search App")]],
        runningItems: [runningItem(id: "search", name: "Search App")],
        allDesktopsAppIDs: ["search"]
    )

    try expect(
        model.searchOnlyItems.first?.isAssignedToAllDesktops == true,
        "the exact stored Search Only identity should retain its All Desktops marker"
    )
}

func testSwitcherIconSourcePrefersResolvedBundle() throws {
    let codexPath = "/Applications/Codex.app"
    let item = SwitcherItem(
        id: "com.openai.codex",
        name: "Codex",
        application: nil,
        launchURL: URL(fileURLWithPath: "/Applications/Other.app"),
        iconPath: codexPath
    )
    let preferredPath = SwitcherIconSourceResolver.preferredPath(for: item) { path in
        path == codexPath || path == "/Applications/Other.app"
    }

    try expect(preferredPath == codexPath, "the resolved app bundle should own the switcher icon")
}

func testSwitcherRowsMergedMode() throws {
    let rows = makeRows(mode: .mergedIntoCollections)
    try expect(rows.count == 2, "merged mode should only render collection rows")
    try expect(itemNames(rows[0]) == ["Alpha", "Shared", "Unknown"], "collection 1 should merge shared apps")
    try expect(itemNames(rows[1]) == ["Beta", "Shared"], "collection 2 should merge shared apps")
}

func testSwitcherRowsTopMode() throws {
    let rows = makeRows(mode: .separateTopRow)
    try expect(rows.count == 3, "top mode should render an extra everywhere row")
    try expect(rows[0].isEverywhereRow, "first row should be the everywhere row")
    try expect(itemNames(rows[0]) == ["Shared"], "everywhere row should contain shared apps")
    try expect(itemNames(rows[1]) == ["Alpha", "Unknown"], "collection 1 should not duplicate shared apps")
    try expect(itemNames(rows[2]) == ["Beta"], "collection 2 should not duplicate shared apps")
}

func testSwitcherQuickAccessAndCollectionRowsCoexist() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .separateTopRow,
        collectionApps: [
            context.configurations[0].id.uuidString: [known("shared", "Shared")],
            "__every__": [known("shared", "Shared")]
        ],
        runningItems: [runningItem(id: "shared", name: "Shared")]
    )

    try expect(rows[0].items.map(\.name) == ["Shared"], "quick access should contain the app")
    try expect(rows[1].items.map(\.name) == ["Shared"], "the explicit collection should independently contain the app")
    try expect(rows[2].items.isEmpty, "other collections should not inherit quick-access membership")
}

func testSwitcherRowsBlocklistFiltering() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .mergedIntoCollections,
        collectionApps: [
            context.configurations[0].id.uuidString: [known("blocked", "Blocked")],
            "__every__": [known("shared", "Shared")]
        ],
        blockedIDs: ["blocked", "shared"],
        runningItems: [
            runningItem(id: "blocked", name: "Blocked"),
            runningItem(id: "shared", name: "Shared")
        ]
    )

    try expect(rows.count == 2, "blocklist test should render collection rows")
    try expect(rows[0].items.isEmpty, "blocked assigned apps should not be shown or re-added as unknown")
    try expect(rows[1].items.isEmpty, "blocked shared apps should not be merged")
}

func testSwitcherRowsAliasAssignment() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .hidden,
        collectionApps: [
            context.configurations[0].id.uuidString: [known("alias-alpha", "Stored Alpha")]
        ],
        runningItems: [
            runningItem(id: "alpha", name: "Alpha", aliases: ["alias-alpha"])
        ]
    )

    try expect(rows.count == 2, "alias assignment should keep normal collection rows")
    try expect(itemNames(rows[0]) == ["Alpha"], "stored alias should resolve to the running app")
    try expect(rows[0].items.first?.id == "alpha", "resolved alias should use the running app identity")
    try expect(rows[1].items.isEmpty, "alias-resolved app should not be re-added as unknown elsewhere")
}

func testSwitcherRowsStaleRuntimeAssignmentResolvesByStableAlias() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .hidden,
        collectionApps: [
            context.configurations[1].id.uuidString: [known("old-runtime-alpha", "Stored Alpha")]
        ],
        runningItems: [
            runningItem(id: "current-alpha", name: "Alpha", aliases: ["stable-alpha"])
        ],
        equivalentStoredIDs: { id in
            id == "old-runtime-alpha" ? [id, "stable-alpha"] : [id]
        }
    )

    try expect(rows.count == 2, "stale runtime assignment should keep collection rows")
    try expect(rows[0].items.isEmpty, "stable-resolved app should not appear as unknown in collection 1")
    try expect(itemNames(rows[1]) == ["Alpha"], "stale runtime ID should resolve to the uniquely matching running app")
    try expect(rows[1].items.first?.id == "current-alpha", "resolved stale runtime should use the current running identity")
}

func testSwitcherRowsAmbiguousStaleRuntimeAssignmentStaysUnassigned() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .hidden,
        collectionApps: [
            context.configurations[1].id.uuidString: [known("old-runtime-code", "Stored Code")]
        ],
        runningItems: [
            runningItem(id: "current-code-1", name: "Code 1", aliases: ["stable-code"]),
            runningItem(id: "current-code-2", name: "Code 2", aliases: ["stable-code"])
        ],
        equivalentStoredIDs: { id in
            id == "old-runtime-code" ? [id, "stable-code"] : [id]
        }
    )

    try expect(rows.count == 2, "ambiguous stale runtime assignment should keep collection rows")
    try expect(
        itemNames(rows[0]) == ["Code 1", "Code 2"],
        "ambiguous stable matches should remain visibly unassigned in collection 1"
    )
    try expect(itemNames(rows[1]) == ["Stored Code"], "ambiguous stable match should keep the stored launch item")
}

func testSwitcherRowsVariantAssignmentDoesNotMatchSharedTargetAlias() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .hidden,
        collectionApps: [
            context.configurations[1].id.uuidString: [known("firefox-4", "Firefox 4")]
        ],
        runningItems: [
            runningItem(id: "firefox-4", name: "Firefox 4", aliases: ["firefox-4", "org.mozilla.firefox"]),
            runningItem(id: "firefox-5", name: "Firefox 5", aliases: ["firefox-5", "org.mozilla.firefox"])
        ],
        equivalentStoredIDs: { id in
            id == "firefox-4" ? [id, "firefox-4"] : [id]
        }
    )

    try expect(rows.count == 2, "variant assignment should keep collection rows")
    try expect(itemNames(rows[0]) == ["Firefox 5"], "unassigned sibling variant should stay unknown in collection 1")
    try expect(itemNames(rows[1]) == ["Firefox 4"], "assigned variant should be the only sibling in its collection")
}

func testSwitcherIdentityMatcherRejectsAmbiguousParallAliases() throws {
    let candidates = [
        SwitcherModelRunningItem(
            id: "firefox-4",
            aliases: ["firefox-4", "org.mozilla.firefox", "/Applications/Firefox.app"],
            item: item("firefox-4", "Firefox 4")
        ),
        SwitcherModelRunningItem(
            id: "firefox-5",
            aliases: ["firefox-5", "org.mozilla.firefox", "/Applications/Firefox.app"],
            item: item("firefox-5", "Firefox 5")
        )
    ]

    let ambiguous = SwitcherIdentityMatcher.uniqueMatch(
        for: ["org.mozilla.firefox"],
        in: candidates,
        id: \.id,
        aliases: \.aliases
    )
    let direct = SwitcherIdentityMatcher.uniqueMatch(
        for: ["firefox-5", "org.mozilla.firefox"],
        in: candidates,
        id: \.id,
        aliases: \.aliases
    )

    try expect(ambiguous == nil, "shared target aliases must not select an arbitrary Parall sibling")
    try expect(direct?.id == "firefox-5", "a shortcut bundle ID should select its exact Parall sibling")
}

func testSwitcherIdentityQueryKeepsBundlePathsExact() throws {
    let chatGPT1 = "/TestHome/Applications/Chrome Apps.localized/ChatGPT 1.app"
    let chatGPT5 = "/TestHome/Applications/Chrome Apps.localized/ChatGPT 5.app"
    let sharedBundleID = "com.google.Chrome.app.shared-web-app"
    let query = SwitcherIdentityQuery.storedApp(
        storedID: chatGPT1,
        stableID: chatGPT1,
        equivalentIdentifiers: [chatGPT1, sharedBundleID]
    )
    let candidates = [
        runningItem(id: chatGPT5, name: "ChatGPT 5", aliases: [sharedBundleID])
    ]
    let match = SwitcherIdentityMatcher.uniqueMatch(
        for: query,
        in: candidates,
        id: \.id,
        aliases: \.aliases
    )

    try expect(query.aliasIdentifiers.isEmpty, "stored app bundle paths must not use shared bundle aliases")
    try expect(query.requiresExactApplicationInstance, "stored app bundle paths must launch an exact new instance")
    try expect(match == nil, "ChatGPT 1 must not resolve to a running ChatGPT 5 process")
}

func testSwitcherIdentityQueryAllowsAliasBasedReuse() throws {
    let query = SwitcherIdentityQuery.storedApp(
        storedID: "app.parall.mac.firefox-4",
        stableID: "app.parall.mac.firefox-4",
        equivalentIdentifiers: ["app.parall.mac.firefox-4", "org.mozilla.firefox"]
    )

    try expect(!query.requiresExactApplicationInstance, "bundle-ID identities should continue to reuse an exact matched process")
}

func testSwitcherRowsKeepChromeShortcutVariantsDistinct() throws {
    let context = switcherBuilderContext()
    let chatGPT1 = "/TestHome/Applications/Chrome Apps.localized/ChatGPT 1.app"
    let chatGPT5 = "/TestHome/Applications/Chrome Apps.localized/ChatGPT 5.app"
    let sharedBundleID = "com.google.Chrome.app.shared-web-app"
    let rows = makeRows(
        mode: .hidden,
        collectionApps: [
            context.configurations[0].id.uuidString: [known(chatGPT1, "ChatGPT 1")],
            context.configurations[1].id.uuidString: [known(chatGPT5, "ChatGPT 5")]
        ],
        runningItems: [
            SwitcherModelRunningItem(
                id: chatGPT5,
                aliases: [chatGPT5, sharedBundleID],
                item: SwitcherItem(
                    id: chatGPT5,
                    name: "ChatGPT 5",
                    application: .current,
                    launchURL: nil,
                    iconPath: nil
                )
            )
        ],
        identityQueryForStoredID: { storedID in
            SwitcherIdentityQuery.storedApp(
                storedID: storedID,
                stableID: storedID,
                equivalentIdentifiers: [storedID, sharedBundleID]
            )
        }
    )

    try expect(itemNames(rows[0]) == ["ChatGPT 1"], "the stopped ChatGPT 1 shortcut should retain its own row identity")
    try expect(rows[0].items[0].isRunning == false, "ChatGPT 1 must remain launchable while only ChatGPT 5 is running")
    try expect(itemNames(rows[1]) == ["ChatGPT 5"], "the running ChatGPT 5 shortcut should retain its own row identity")
    try expect(rows[1].items[0].isRunning, "the exact ChatGPT 5 bundle path should attach to its live process")
}

func testSwitcherRowsMultiCollectionAssignment() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .hidden,
        collectionApps: [
            context.configurations[0].id.uuidString: [known("gamma", "Gamma")],
            context.configurations[1].id.uuidString: [known("gamma", "Gamma")]
        ],
        runningItems: [
            runningItem(id: "gamma", name: "Gamma")
        ]
    )

    try expect(rows.count == 2, "multi-collection assignment should keep collection rows")
    try expect(itemNames(rows[0]) == ["Gamma"], "first collection should include the assigned app")
    try expect(itemNames(rows[1]) == ["Gamma"], "second collection should include the same assigned app")
}

func testSwitcherRowsAddUnexpectedlyPresentApps() throws {
    let model = makeModel(mode: .hidden)
    let targetSpaceIDsByConfigurationID = [
        model.rows[0].configuration.id: Set<SpaceID>([10]),
        model.rows[1].configuration.id: Set<SpaceID>([20])
    ]
    let candidates = model.rows.flatMap(\.items) + model.everywhereItems
    let enrichedRows = SwitcherUnexpectedItemPlanner.addingUnexpectedItems(
        to: model.rows,
        candidates: candidates,
        everywhereItemKeys: Set(model.everywhereItems.map(\.dedupeKey)),
        spaceIDsByItemKey: [
            "id:alpha": [10],
            "id:beta": [10],
            "id:shared": [10],
            "id:unknown": [10]
        ],
        targetSpaceIDsByConfigurationID: targetSpaceIDsByConfigurationID,
        spaceDescriptorsBySpaceID: [
            10: SwitcherUnexpectedSpaceDescriptor(displayID: "m1", label: "M1 D1", order: 1),
            20: SwitcherUnexpectedSpaceDescriptor(displayID: "m1", label: "M1 D2", order: 2)
        ],
        sortItems: { $0.name < $1.name }
    )

    let unexpectedItems = enrichedRows[0].items.filter {
        $0.collectionRole == .unexpectedlyPresent
    }
    try expect(unexpectedItems.map(\.name) == ["Beta"], "an app assigned elsewhere but physically present should be appended")
    try expect(unexpectedItems.first?.unexpectedTargetLabels == ["M1 D2"], "unexpected apps should suggest their assigned desktop on the same monitor")
    try expect(!enrichedRows[0].items.contains(where: { $0.name == "Shared" }), "Everywhere apps should not be marked as unexpected")
    try expect(enrichedRows[1].items.allSatisfy { $0.collectionRole == .assigned }, "the assigned collection should keep the normal role")

    let refreshedRows = SwitcherUnexpectedItemPlanner.addingUnexpectedItems(
        to: enrichedRows,
        candidates: candidates,
        everywhereItemKeys: Set(model.everywhereItems.map(\.dedupeKey)),
        spaceIDsByItemKey: ["id:beta": [20]],
        targetSpaceIDsByConfigurationID: targetSpaceIDsByConfigurationID,
        spaceDescriptorsBySpaceID: [
            10: SwitcherUnexpectedSpaceDescriptor(displayID: "m1", label: "M1 D1", order: 1),
            20: SwitcherUnexpectedSpaceDescriptor(displayID: "m1", label: "M1 D2", order: 2)
        ],
        sortItems: { $0.name < $1.name }
    )
    try expect(
        refreshedRows[0].items.allSatisfy { $0.collectionRole == .assigned },
        "refreshing placement should remove stale unexpected items"
    )
}

func testSwitcherRowsDoNotPromoteSearchOnlyAppsToUnexpectedItems() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(mode: .hidden, runningItems: [])
    var searchOnly = item("search", "Search App")
    searchOnly.collectionRole = .searchOnly

    let enrichedRows = SwitcherUnexpectedItemPlanner.addingUnexpectedItems(
        to: rows,
        candidates: [searchOnly],
        everywhereItemKeys: [],
        spaceIDsByItemKey: [searchOnly.dedupeKey: [10]],
        targetSpaceIDsByConfigurationID: [context.configurations[0].id: [10]],
        spaceDescriptorsBySpaceID: [:],
        sortItems: { $0.name < $1.name }
    )

    try expect(
        enrichedRows.flatMap(\.items).allSatisfy { $0.id != "search" },
        "Search Only apps must not create a local unexpected copy that masks their remote search target"
    )
}

func testSwitcherDisplayedRowsIncludeEverywhere() throws {
    let rows = makeRows(mode: .separateTopRow)

    let displayedRows = SwitcherRowDisplayPlanner.displayedRows(
        rows: rows,
        selectedIndex: 1,
        returnIndexFromEverywhere: nil,
        selectedConfigurationID: rows[1].configuration.id
    )

    try expect(
        displayedRows == [
            SwitcherDisplayedRowPlan(rowIndex: 0, role: "everywhere"),
            SwitcherDisplayedRowPlan(rowIndex: 2, role: "previous"),
            SwitcherDisplayedRowPlan(rowIndex: 1, role: "current")
        ],
        "selected collection should render everywhere, previous, and current rows without duplicate neighbors"
    )
}

func testSwitcherDisplayedRowsUseEverywhereReturnRow() throws {
    let rows = makeRows(mode: .separateTopRow)

    let displayedRows = SwitcherRowDisplayPlanner.displayedRows(
        rows: rows,
        selectedIndex: 0,
        returnIndexFromEverywhere: 2,
        selectedConfigurationID: rows[1].configuration.id
    )

    try expect(
        displayedRows == [
            SwitcherDisplayedRowPlan(rowIndex: 0, role: "current"),
            SwitcherDisplayedRowPlan(rowIndex: 2, role: "next")
        ],
        "everywhere selection should show the return collection row beneath it"
    )
}

func testSwitcherLayoutScalesUpWithoutWrapping() throws {
    let row = layoutRow(itemCount: 3, name: "Current")
    let engine = SwitcherLayoutEngine(
        visibleFrame: NSRect(x: 0, y: 0, width: 1600, height: 1000),
        displayedRows: [SwitcherLayoutRow(row: row, role: "current")],
        selectedRowID: row.configuration.id,
        orderedDisplayIDs: ["m1"]
    )

    let metrics = engine.metrics()

    try expect(metrics.currentAppearance.imageSize > 64, "few apps should allow current row icons to grow")
    try expect(metrics.currentAppearance.imageSize <= 128.01, "current row icons should stay within the default 2x cap")
    try expect(metrics.iconColumns >= 3, "scaling should preserve the base one-row column count")
    try expect(metrics.panelWidth <= 1520, "panel should fit within visible width minus margin")
}

func testSwitcherLayoutCanKeepFixedIconSizes() throws {
    let row = layoutRow(itemCount: 3, name: "Current")
    let engine = SwitcherLayoutEngine(
        visibleFrame: NSRect(x: 0, y: 0, width: 1600, height: 1000),
        displayedRows: [SwitcherLayoutRow(row: row, role: "current")],
        selectedRowID: row.configuration.id,
        orderedDisplayIDs: ["m1"],
        fitsIconSizesToAvailableSpace: false
    )

    let metrics = engine.metrics()

    try expect(
        abs(metrics.currentAppearance.imageSize - 64) < 0.01,
        "disabled dynamic sizing should keep the selected row at its base icon size"
    )
    try expect(metrics.iconColumns >= 3, "fixed sizing should retain normal wrapping behavior")
}

func testSwitcherLayoutShrinksBeforeAddingRows() throws {
    let row = layoutRow(itemCount: 6, name: "Crowded")
    let engine = SwitcherLayoutEngine(
        visibleFrame: NSRect(x: 0, y: 0, width: 420, height: 260),
        displayedRows: [SwitcherLayoutRow(row: row, role: "current")],
        selectedRowID: row.configuration.id,
        orderedDisplayIDs: ["m1"]
    )

    let metrics = engine.metrics()

    try expect(abs(metrics.currentAppearance.imageSize - 64) < 0.01, "narrow layouts should stay at base scale before wrapping")
    try expect(metrics.iconColumns >= 1, "narrow layouts should still expose at least one column")
    try expect(metrics.panelWidth <= 340.01, "panel should fit within the narrow visible width margin")
    try expect(metrics.panelHeight <= 180.01, "panel should fit within the constrained visible height margin")
}

func testSwitcherDesktopTextIncludesDesktopNames() throws {
    let configuration = DesktopConfiguration(
        id: UUID(),
        name: "Work",
        assignments: ["m1": 1, "m2": 4]
    )
    let text = SwitcherLayoutEngine.desktopText(
        for: configuration,
        orderedDisplayIDs: ["m1", "m2"],
        desktopNames: ["1": "Mail", "4": "Coding"]
    )
    try expect(text == "D1 - Mail D4 - Coding", "switcher titles should include desktop names")
}

func testSwitcherModifiersReturnFromEverywhereRow() throws {
    var stateMachine = SwitcherModifierStateMachine()
    stateMachine.reset(commandDown: false, optionDown: true)

    try expect(
        stateMachine.actions(commandDown: true, optionDown: true, selectedRowIsEverywhere: false) == [.selectEverywhereRow],
        "pressing Command while holding Option should select the Everywhere row"
    )
    try expect(
        stateMachine.actions(commandDown: false, optionDown: true, selectedRowIsEverywhere: true) == [.returnFromEverywhereRow],
        "releasing Command while still holding Option should return to the previous collection row"
    )
}

func testSwitcherModifiersOptionReturnsFromEverywhereRow() throws {
    var stateMachine = SwitcherModifierStateMachine()
    stateMachine.reset(commandDown: false, optionDown: false)

    try expect(
        stateMachine.actions(commandDown: false, optionDown: true, selectedRowIsEverywhere: true) == [.returnFromEverywhereRow],
        "pressing Option on the Everywhere row should return to the previous collection row"
    )
}
