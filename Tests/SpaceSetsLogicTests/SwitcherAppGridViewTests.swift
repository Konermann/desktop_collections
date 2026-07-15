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
