import AppKit

func testSwitcherSettingsGridResizesItsDocument() throws {
    let root = makeTabStack()
    let candidateGrid = settingsGrid(itemCount: 9)
    let quickAccessLabel = NSTextField(labelWithString: "Every Collection (Quick Access)")
    let quickAccessGrid = settingsGrid(itemCount: 10)
    let workLabel = NSTextField(labelWithString: "Work")
    let workGrid = settingsGrid(itemCount: 4)

    for view in [candidateGrid, quickAccessLabel, quickAccessGrid, workLabel, workGrid] {
        root.addArrangedSubview(view)
    }
    for grid in [candidateGrid, quickAccessGrid, workGrid] {
        grid.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }

    guard let scrollView = makeTabContainer(root) as? TabScrollView,
          let document = scrollView.documentView else {
        throw TestFailure(description: "expected a settings tab scroll view")
    }

    resizeSettingsScrollView(scrollView, width: 856)
    let narrowDocumentHeight = document.frame.height
    try expect(candidateGrid.frame.height == 96, "nine apps should fit in one narrow row")
    try expect(quickAccessGrid.frame.height == 202, "ten apps should wrap to two narrow rows")
    try expect(
        !workLabel.frame.intersects(quickAccessGrid.frame),
        "the next collection label must not overlap both wrapped rows: label=\(workLabel.frame) grid=\(quickAccessGrid.frame) root=\(root.frame)"
    )

    resizeSettingsScrollView(scrollView, width: 1_200)
    let wideDocumentHeight = document.frame.height
    try expect(quickAccessGrid.frame.height == 96, "the wrapped row should collapse after widening")
    try expect(
        !workLabel.frame.intersects(quickAccessGrid.frame),
        "the next collection label must not overlap the collapsed grid: label=\(workLabel.frame) grid=\(quickAccessGrid.frame)"
    )
    try expect(
        wideDocumentHeight < narrowDocumentHeight,
        "the scroll document should shrink when a grid loses a row: narrow=\(narrowDocumentHeight) wide=\(wideDocumentHeight) root=\(root.fittingSize.height)"
    )

    resizeSettingsScrollView(scrollView, width: 856)
    try expect(quickAccessGrid.frame.height == 202, "the second row should return after narrowing")
    try expect(
        document.frame.height > wideDocumentHeight,
        "the scroll document should grow when a grid gains a row"
    )
}

func testSwitcherSettingsGridRapidResizeUsesFinalWidth() throws {
    let root = makeTabStack()
    let grid = settingsGrid(itemCount: 20)
    let followingLabel = NSTextField(labelWithString: "Following Section")
    root.addArrangedSubview(grid)
    root.addArrangedSubview(followingLabel)
    grid.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

    guard let scrollView = makeTabContainer(root) as? TabScrollView,
          let document = scrollView.documentView else {
        throw TestFailure(description: "expected a settings tab scroll view")
    }

    for width in [856.0, 1_500.0, 940.0, 1_240.0] {
        scrollView.frame = NSRect(x: 0, y: 0, width: width, height: 240)
        scrollView.layoutSubtreeIfNeeded()
    }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
    document.layoutSubtreeIfNeeded()

    try expect(
        abs(document.frame.width - scrollView.contentView.bounds.width) < 0.5,
        "the scroll document should settle on the latest viewport width"
    )
    try expect(
        abs(grid.frame.height - grid.calculatedHeight(for: grid.bounds.width)) < 0.5,
        "the grid height should match the final wrapped layout"
    )
    try expect(
        !followingLabel.frame.intersects(grid.frame),
        "the section after a rapidly resized grid must not overlap it"
    )
}

func testSwitcherSettingsGridRoutesRenameAction() throws {
    let grid = SwitcherAppGridView()
    var didActivate = false
    var didRename = false
    var didRemove = false
    grid.items = [SwitcherAppGridItem(
        id: "app",
        title: "App",
        onActivate: { didActivate = true },
        onRename: { didRename = true },
        onRemove: { didRemove = true }
    )]
    grid.frame = NSRect(x: 0, y: 0, width: 82, height: 96)
    grid.layoutSubtreeIfNeeded()

    try expect(grid.handleMouseDown(at: NSPoint(x: 45, y: 13)), "rename control should handle the click")
    try expect(didRename, "rename action should run")
    try expect(!didActivate && !didRemove, "rename should not activate or remove the app")
}

func testSwitcherSettingsGridIgnoresScrolledOutClicks() throws {
    let root = makeTabStack()
    let grid = SwitcherAppGridView()
    var activationCount = 0
    grid.items = [SwitcherAppGridItem(
        id: "app",
        title: "App",
        onActivate: { activationCount += 1 }
    )]
    let spacer = NSView()
    spacer.translatesAutoresizingMaskIntoConstraints = false
    spacer.heightAnchor.constraint(equalToConstant: 400).isActive = true

    root.addArrangedSubview(grid)
    root.addArrangedSubview(spacer)
    grid.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    spacer.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

    guard let scrollView = makeTabContainer(root) as? TabScrollView else {
        throw TestFailure(description: "expected a settings tab scroll view")
    }
    resizeSettingsScrollView(scrollView, width: 320)

    let itemPoint = NSPoint(x: 20, y: 20)
    try expect(grid.handleVisibleMouseDown(at: itemPoint), "a visible grid item should receive clicks")
    try expect(activationCount == 1, "the visible grid item should activate once")

    scrollView.contentView.scroll(to: NSPoint(x: 0, y: 180))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    try expect(
        !grid.handleVisibleMouseDown(at: itemPoint),
        "a grid item outside the scroll view's visible clip must not consume clicks"
    )
    try expect(activationCount == 1, "the scrolled-out grid item must not activate")
}

func testSwitcherSettingsNestedGridSettlesAfterKeyboardResize() throws {
    let root = makeTabStack()
    var wrappedGrid: SwitcherAppGridView!
    var followingLabel: NSTextField!
    addSettingsGroup(
        title: "Switcher App Collections",
        description: "Test section",
        to: root,
        usesWidthAwareLayout: true
    ) { group in
        let rows = intrinsicHeightVerticalStack(spacing: 10)
        wrappedGrid = settingsGrid(itemCount: 12)
        followingLabel = NSTextField(labelWithString: "Following Collection")
        rows.addArrangedSubview(wrappedGrid)
        rows.addArrangedSubview(followingLabel)
        wrappedGrid.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
        group.addArrangedSubview(rows)
        rows.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
    }
    let followingSection = NSTextField(labelWithString: "Window per Collection")
    root.addArrangedSubview(followingSection)

    guard let scrollView = makeTabContainer(root) as? TabScrollView else {
        throw TestFailure(description: "expected a settings tab scroll view")
    }
    resizeSettingsScrollView(scrollView, width: 1_200)
    scrollView.frame = NSRect(x: 0, y: 0, width: 620, height: 240)
    scrollView.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
    scrollView.documentView?.layoutSubtreeIfNeeded()

    try expect(
        abs(wrappedGrid.frame.height - wrappedGrid.calculatedHeight(for: wrappedGrid.bounds.width)) < 0.5,
        "a keyboard-style resize should settle the wrapped grid height"
    )
    try expect(
        !followingLabel.frame.intersects(wrappedGrid.frame),
        "the next collection label must follow the resized grid"
    )
    guard let groupBox = root.arrangedSubviews.first else {
        throw TestFailure(description: "expected the settings group")
    }
    try expect(
        !followingSection.frame.intersects(groupBox.frame),
        "the next settings section must follow the resized nested grid"
    )
}

func testSwitcherSettingsWidthAwareGroupsKeepNaturalSpacing() throws {
    let root = makeTabStack()
    var firstGrid: SwitcherAppGridView!
    var secondGrid: SwitcherAppGridView!
    addSettingsGroup(
        title: "Switcher App Collections",
        description: "First responsive section",
        to: root,
        usesWidthAwareLayout: true
    ) { group in
        firstGrid = settingsGrid(itemCount: 20)
        group.addArrangedSubview(firstGrid)
        firstGrid.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
    }
    addSettingsGroup(
        title: "Window per Collection",
        description: "Second responsive section",
        to: root,
        usesWidthAwareLayout: true
    ) { group in
        secondGrid = settingsGrid(itemCount: 12)
        group.addArrangedSubview(secondGrid)
        secondGrid.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
    }

    guard let scrollView = makeTabContainer(root) as? TabScrollView,
          let document = scrollView.documentView else {
        throw TestFailure(description: "expected a settings tab scroll view")
    }
    resizeSettingsScrollView(scrollView, width: 1_300)
    scrollView.frame = NSRect(x: 0, y: 0, width: 690, height: 240)
    scrollView.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
    document.layoutSubtreeIfNeeded()

    try expect(firstGrid.frame.height > 96, "the first grid should wrap after a keyboard resize")
    try expect(secondGrid.frame.height > 96, "the second grid should wrap after a keyboard resize")
    let groups = root.arrangedSubviews.compactMap { $0 as? WidthAwareSettingsGroupView }
    try expect(groups.count == 2, "expected two width-aware settings groups")
    for group in groups {
        try expect(
            abs(group.frame.height - group.intrinsicContentSize.height) < 0.5,
            "each responsive group should use its measured natural height"
        )
    }

    let firstFrame = groups[0].frame
    let secondFrame = groups[1].frame
    let gap = max(firstFrame.minY, secondFrame.minY) - min(firstFrame.maxY, secondFrame.maxY)
    try expect(!firstFrame.intersects(secondFrame), "responsive settings groups must not overlap")
    try expect(
        abs(gap - root.spacing) < 0.5,
        "responsive settings groups should retain the stack's fixed spacing: gap=\(gap)"
    )
    try expect(
        document.frame.height < groups.reduce(32) { $0 + $1.frame.height } + root.spacing + 1,
        "the scroll document must not retain phantom vertical space"
    )
}

func testSwitcherSettingsWidthAwareGroupPreservesGridHitTesting() throws {
    let root = makeTabStack()
    var grid: SwitcherAppGridView!
    var activatedIndex: Int?
    var renamedIndex: Int?
    addSettingsGroup(
        title: "Switcher App Collections",
        description: "Interactive responsive section",
        to: root,
        usesWidthAwareLayout: true
    ) { group in
        grid = SwitcherAppGridView()
        grid.items = (0..<12).map { (index: Int) -> SwitcherAppGridItem in
            SwitcherAppGridItem(
                id: "app-\(index)",
                title: "App \(index)",
                onActivate: { activatedIndex = index },
                onRename: { renamedIndex = index }
            )
        }
        group.addArrangedSubview(grid)
        grid.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
    }

    guard let scrollView = makeTabContainer(root) as? TabScrollView else {
        throw TestFailure(description: "expected a settings tab scroll view")
    }
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 690, height: 300),
        styleMask: [.titled, .resizable],
        backing: .buffered,
        defer: false
    )
    window.contentView = scrollView
    resizeSettingsScrollView(scrollView, width: 690)
    window.contentView?.layoutSubtreeIfNeeded()

    let layout = SwitcherAppGridLayout()
    let secondRowIndex = layout.columnCount(for: grid.bounds.width) + 1
    let secondRowFrame = layout.itemFrame(at: secondRowIndex, width: grid.bounds.width)
    let secondRowIconPoint = NSPoint(x: secondRowFrame.minX + 20, y: secondRowFrame.minY + 20)
    let secondRowRenamePoint = NSPoint(
        x: secondRowFrame.maxX - 13,
        y: secondRowFrame.minY + 13
    )
    let hitTestContainer = scrollView.superview ?? scrollView
    let iconPoint = grid.convert(secondRowIconPoint, to: hitTestContainer)
    let renamePoint = grid.convert(secondRowRenamePoint, to: hitTestContainer)
    guard let iconHit = scrollView.hitTest(iconPoint),
          let renameHit = scrollView.hitTest(renamePoint) else {
        throw TestFailure(description: "responsive settings grid should remain hit-testable")
    }
    try expect(
        iconHit === grid || iconHit.isDescendant(of: grid),
        "the second-row icon hit should resolve inside its grid, got \(type(of: iconHit))"
    )
    try expect(
        renameHit === grid || renameHit.isDescendant(of: grid),
        "the rename hit should resolve inside its grid, got \(type(of: renameHit))"
    )
    try expect(
        grid.handleVisibleMouseDown(at: secondRowIconPoint),
        "a visible second-row icon should be routed"
    )
    try expect(activatedIndex == secondRowIndex, "the routed second-row icon should activate its own item")
    try expect(
        grid.handleVisibleMouseDown(at: secondRowRenamePoint),
        "a visible second-row rename control should be routed"
    )
    try expect(renamedIndex == secondRowIndex, "the routed second-row pencil should rename its own item")
}

private func settingsGrid(itemCount: Int) -> SwitcherAppGridView {
    let grid = SwitcherAppGridView()
    grid.items = (0..<itemCount).map { index in
        SwitcherAppGridItem(id: "app-\(index)", title: "App \(index)")
    }
    return grid
}

private func resizeSettingsScrollView(_ scrollView: TabScrollView, width: CGFloat) {
    scrollView.frame = NSRect(x: 0, y: 0, width: width, height: 240)
    scrollView.layoutSubtreeIfNeeded()
    scrollView.relayoutDocument()
    scrollView.documentView?.layoutSubtreeIfNeeded()
}
