import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
func buildWindow() {
    let profiler = SpaceSetsProfiler("SettingsWindow.buildWindow")
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    window.title = "SpaceSets"
    window.minSize = NSSize(width: 900, height: 620)
    window.isReleasedWhenClosed = false
    window.center()

    let contentView = NSView()
    window.contentView = contentView

    let root = NSStackView()
    root.orientation = .vertical
    root.alignment = .leading
    root.spacing = 18
    root.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(root)

    NSLayoutConstraint.activate([
        root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 22),
        root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -22),
        root.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
        root.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -18)
    ])

    let tabView = profiler.measure("make_tab_view") {
        makeSettingsTabView()
    }
    root.addArrangedSubview(tabView)
    tabView.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    settingsTabViewHeightConstraint = tabView.heightAnchor.constraint(equalToConstant: 560)
    settingsTabViewHeightConstraint.isActive = true

    statusLabel = copyableLabel("")
    statusLabel.font = .systemFont(ofSize: 12)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.maximumNumberOfLines = 3
    statusLabel.lineBreakMode = .byWordWrapping
    statusLabel.translatesAutoresizingMaskIntoConstraints = false
    root.addArrangedSubview(statusLabel)
    statusLabel.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

    profiler.measure("install_mouse_monitor") {
        installSettingsWindowMouseMonitor()
    }
    profiler.measure("order_out") {
        window.orderOut(nil)
    }
    profileResult = "result=ok tabs=\(SettingsTab.allCases.count)"
}

func installSettingsWindowMouseMonitor() {
    if let settingsWindowMouseMonitor {
        NSEvent.removeMonitor(settingsWindowMouseMonitor)
        self.settingsWindowMouseMonitor = nil
    }

    settingsWindowMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
        guard let self,
              self.window != nil,
              event.window === self.window else {
            return event
        }

        return self.routeSettingsWindowMouseDown(event) ? nil : event
    }
}

func routeSettingsWindowMouseDown(_ event: NSEvent) -> Bool {
    if routeSwitcherAssignmentClick(event) {
        return true
    }

    if routeCollectionNameClick(event) {
        return true
    }

    return false
}

func routeSwitcherAssignmentClick(_ event: NSEvent) -> Bool {
    guard settingsTabView?.selectedTabViewItem?.identifier as? String == SettingsTab.appSwitcher.rawValue,
          switcherAssignmentCandidateGrid != nil,
          switcherAssignmentCandidateGrid.window === event.window else {
        return false
    }

    let point = switcherAssignmentCandidateGrid.convert(event.locationInWindow, from: nil)
    guard switcherAssignmentCandidateGrid.bounds.contains(point) else {
        return false
    }

    spacesetsDebugLog(
        "window router forwarding app-grid click point=\(NSStringFromPoint(point)) windowPoint=\(NSStringFromPoint(event.locationInWindow))",
        category: "MouseRouter"
    )
    return switcherAssignmentCandidateGrid.handleMouseDown(at: point, source: "window-router")
}

func routeCollectionNameClick(_ event: NSEvent) -> Bool {
    guard settingsTabView?.selectedTabViewItem?.identifier as? String == SettingsTab.collections.rawValue,
          collectionTableView != nil,
          collectionTableView.window === event.window else {
        return false
    }

    let point = collectionTableView.convert(event.locationInWindow, from: nil)
    guard collectionTableView.bounds.contains(point) else {
        return false
    }

    let row = collectionTableView.row(at: point)
    let column = collectionTableView.column(at: point)
    guard row >= 0,
          column >= 0,
          collectionTableView.tableColumns.indices.contains(column),
          collectionTableView.tableColumns[column].identifier == Self.collectionNameColumnID else {
        return false
    }

    spacesetsDebugLog(
        "window router collection-name click row=\(row) column=\(column) point=\(NSStringFromPoint(point)) clickCount=\(event.clickCount)",
        category: "MouseRouter"
    )
    editCollectionName(at: row)
    return true
}

func makeSettingsTabView() -> NSTabView {
    let profiler = SpaceSetsProfiler("SettingsWindow.makeTabs")
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    let tabView = NSTabView()
    tabView.translatesAutoresizingMaskIntoConstraints = false
    tabView.tabViewType = .topTabsBezelBorder
    tabView.delegate = self

    builtSettingsTabs.removeAll()
    let initialTab = SettingsTab.collections
    for tab in SettingsTab.allCases {
        profiler.measure("make_tab", metadata: "tab=\(tab.rawValue)") {
            let item = NSTabViewItem(identifier: tab.rawValue)
            item.label = tab.title
            if tab == initialTab {
                item.view = makeSettingsTabContent(for: tab)
                builtSettingsTabs.insert(tab)
            } else {
                item.view = makeDeferredSettingsTabPlaceholder()
            }
            tabView.addTabViewItem(item)
        }
    }

    settingsTabView = tabView
    profileResult = "result=ok tabs=\(tabView.numberOfTabViewItems)"
    return tabView
}

func makeDeferredSettingsTabPlaceholder() -> NSView {
    let view = NSView()
    view.autoresizingMask = [.width, .height]
    return view
}

@discardableResult
func ensureSettingsTabContent(for item: NSTabViewItem?) -> SettingsTab? {
    guard let item,
          let rawValue = item.identifier as? String,
          let tab = SettingsTab(rawValue: rawValue) else {
        return nil
    }

    guard !builtSettingsTabs.contains(tab) else {
        return tab
    }

    SpaceSetsProfiler.measure(
        "SettingsWindow.buildLazyTab",
        thresholdMs: 5,
        metadata: "tab=\(tab.rawValue)"
    ) {
        item.view = makeSettingsTabContent(for: tab)
        builtSettingsTabs.insert(tab)
        if let settingsTabView {
            item.view?.frame = settingsTabView.contentRect
            item.view?.autoresizingMask = [.width, .height]
        }
    }
    return tab
}

func selectedSettingsTab() -> SettingsTab? {
    guard let rawValue = settingsTabView?.selectedTabViewItem?.identifier as? String else {
        return nil
    }
    return SettingsTab(rawValue: rawValue)
}

func isSelectedSettingsTab(_ tab: SettingsTab) -> Bool {
    selectedSettingsTab() == tab
}

func refreshSelectedSettingsTabControls() {
    guard let selectedTab = selectedSettingsTab() else {
        return
    }
    ensureSettingsTabContent(for: settingsTabView?.selectedTabViewItem)

    let profiler = SpaceSetsProfiler(
        "SettingsWindow.refreshSelectedTabControls",
        metadata: "tab=\(selectedTab.rawValue)"
    )
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    switch selectedTab {
    case .collections:
        profiler.measure("refresh_collections") {
            refreshCollectionsTabControls()
        }
    case .shortcuts:
        profiler.measure("refresh_shortcuts") {
            refreshShortcutFields()
        }
    case .appSwitcher:
        profiler.measure("refresh_switcher_toggles") {
            refreshSwitcherAutoHighlightControl()
            refreshSwitcherCollectionBrowsingControl()
            refreshSwitcherViewerSharedAppsControl()
            refreshSwitcherReopenWithoutWindowsControl()
        }
        profiler.measure("refresh_blocklist") {
            refreshSwitcherBlocklistControls()
        }
        profiler.measure("refresh_assignment") {
            refreshSwitcherAssignmentControls()
        }
    case .settings:
        profiler.measure("refresh_settings") {
            refreshStartAtLoginMenuItem()
            refreshSwitcherViewerSharedAppsControl()
            refreshSwitcherReopenWithoutWindowsControl()
        }
    case .spaces:
        break
    }
    profileResult = "result=ok tab=\(selectedTab.rawValue)"
}

func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
    guard !isCalculatingSettingsWindowSize else {
        return
    }

    let selectedTab = ensureSettingsTabContent(for: tabViewItem)
    spacesetsDebugLog("selected settings tab \(tabViewItem?.label ?? "<none>")", category: "Window")
    scheduleSettingsTabLayout()
    if selectedTab == .appSwitcher {
        DispatchQueue.main.async { [weak self] in
            self?.refreshSelectedSettingsTabControls()
            self?.switcherAssignmentCandidateGrid?.layoutSubtreeIfNeeded()
            self?.switcherAssignmentCandidateGrid?.needsDisplay = true
            self?.repairSettingsTabLayout(reason: "app switcher selected")
            self?.spacesetsLogAppSwitcherLayout(reason: "tab selected")
        }
    }
}

func scheduleSettingsTabLayout() {
    guard !isSettingsTabLayoutScheduled else {
        return
    }

    isSettingsTabLayoutScheduled = true
    DispatchQueue.main.async { [weak self] in
        guard let self else {
            return
        }
        self.repairSettingsTabLayout(reason: "scheduled")
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            self.repairSettingsTabLayout(reason: "scheduled second pass")
            self.isSettingsTabLayoutScheduled = false
        }
    }
}

func repairSettingsTabLayout(reason: String) {
    SpaceSetsProfiler.measure(
        "SettingsWindow.repairLayout",
        thresholdMs: 8,
        metadata: "reason=\"\(reason)\" selectedTab=\(selectedSettingsTab()?.rawValue ?? "<none>")"
    ) {
    window?.contentView?.layoutSubtreeIfNeeded()
    settingsTabView?.layoutSubtreeIfNeeded()
    resizeSettingsTabItemViewsToContentRect()
    relayoutSettingsTabScrollViews()
    if !restorePendingSettingsTabScrollPositionIfNeeded() {
        scrollSelectedSettingsTabToTop()
    }
    window?.displayIfNeeded()
    spacesetsDebugLog("repaired settings tab layout reason=\(reason)", category: "Window")
    }
}

func relayoutSettingsTabScrollViews() {
    guard let settingsTabView else {
        return
    }

    for item in settingsTabView.tabViewItems {
        (item.view as? TabScrollView)?.relayoutDocument()
    }
}

func resizeSettingsTabItemViewsToContentRect() {
    guard let settingsTabView else {
        return
    }

    let contentRect = settingsTabView.contentRect
    for item in settingsTabView.tabViewItems {
        guard let view = item.view else {
            continue
        }

        if view.frame != contentRect {
            spacesetsDebugLog(
                "resizing tab view \(item.label) from=\(NSStringFromRect(view.frame)) to=\(NSStringFromRect(contentRect))",
                category: "Window"
            )
            view.frame = contentRect
            view.autoresizingMask = [.width, .height]
        }
    }
}

func calculateInitialSettingsWindowSizeIfNeeded() {
    guard !settingsWindowDidCalculateInitialSize else {
        return
    }

    settingsWindowDidCalculateInitialSize = true
    resizeSettingsWindowToFitAllTabs()
}

func resizeSettingsWindowToFitAllTabs() {
    let profiler = SpaceSetsProfiler("SettingsWindow.resizeToFitAllTabs")
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    guard let window,
          let contentView = window.contentView,
          let settingsTabView,
          let settingsTabViewHeightConstraint else {
        profileResult = "result=missing_controls"
        return
    }

    let selectedItem = settingsTabView.selectedTabViewItem
    isCalculatingSettingsWindowSize = true
    defer {
        isCalculatingSettingsWindowSize = false
        scrollSelectedSettingsTabToTop()
    }

    profiler.measure("initial_layout") {
        contentView.layoutSubtreeIfNeeded()
    }

    let contentWidth = max(contentView.bounds.width, window.minSize.width)
    let currentTabHeight = max(settingsTabView.frame.height, settingsTabViewHeightConstraint.constant)
    let currentContentHeight = max(contentView.bounds.height, window.minSize.height)
    let tabChromeHeight = max(42, settingsTabView.frame.height - settingsTabView.contentRect.height)
    let tabContentHeight = profiler.measure("measure_selected_tab_height") {
        resizeSettingsTabItemViewsToContentRect()
        if let selectedView = selectedItem?.view {
            return selectedSettingsTabContentHeight(selectedView)
        }
        return CGFloat(560)
    }
    let desiredTabHeight = max(560, ceil(tabContentHeight + tabChromeHeight))
    var desiredContentHeight = currentContentHeight - currentTabHeight + desiredTabHeight

    let screenVisibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
    let maxFrameHeight = max(window.minSize.height, (screenVisibleFrame?.height ?? 900) - 28)
    let desiredFrameHeight = window.frameRect(forContentRect: NSRect(
        x: 0,
        y: 0,
        width: contentWidth,
        height: desiredContentHeight
    )).height

    if desiredFrameHeight > maxFrameHeight {
        desiredContentHeight -= desiredFrameHeight - maxFrameHeight
    }

    desiredContentHeight = max(window.minSize.height, desiredContentHeight)
    let adjustedTabHeight = max(360, desiredContentHeight - (currentContentHeight - currentTabHeight))
    settingsTabViewHeightConstraint.constant = adjustedTabHeight
    profiler.measure("final_layout") {
        contentView.layoutSubtreeIfNeeded()
    }

    var frame = window.frame
    let newFrameHeight = window.frameRect(forContentRect: NSRect(
        x: 0,
        y: 0,
        width: contentWidth,
        height: desiredContentHeight
    )).height
    frame.origin.y = frame.maxY - newFrameHeight
    frame.size.height = newFrameHeight
    profiler.measure("set_frame") {
        window.setFrame(frame, display: true, animate: false)
    }
    spacesetsDebugLog(
        "calculated initial settings window tabHeight=\(Int(adjustedTabHeight)) contentHeight=\(Int(desiredContentHeight)) maxTabContent=\(Int(tabContentHeight))",
        category: "Window"
    )
    profileResult = "result=ok tabHeight=\(Int(adjustedTabHeight)) contentHeight=\(Int(desiredContentHeight)) maxTabContent=\(Int(tabContentHeight))"
}

func simulatedSettingsTabContentHeight() -> CGFloat {
    guard let settingsTabView,
          let contentView = window?.contentView else {
        return 560
    }

    var maxHeight: CGFloat = 0
    for item in settingsTabView.tabViewItems {
        let profiler = SpaceSetsProfiler(
            "SettingsWindow.simulateTabHeight",
            metadata: "tab=\"\(item.label)\""
        )
        let height = profiler.measure("measure_tab") {
            settingsTabView.selectTabViewItem(item)
            contentView.layoutSubtreeIfNeeded()
            resizeSettingsTabItemViewsToContentRect()
            (item.view as? TabScrollView)?.relayoutDocument()
            item.view?.layoutSubtreeIfNeeded()
            return item.view.map(selectedSettingsTabContentHeight) ?? 0
        }
        profiler.end("result=ok height=\(Int(height))")
        spacesetsDebugLog("simulated tab \(item.label) contentHeight=\(Int(height))", category: "Window")
        maxHeight = max(maxHeight, height)
    }
    return maxHeight
}

func selectedSettingsTabContentHeight(_ selectedView: NSView) -> CGFloat {
    if let scrollView = selectedView as? TabScrollView,
       let documentView = scrollView.documentView as? TabDocumentView {
        scrollView.relayoutDocument()
        return documentView.preferredHeight(for: scrollView.contentView.bounds.width)
    }

    if let scrollView = selectedView as? NSScrollView,
       let documentView = scrollView.documentView {
        documentView.layoutSubtreeIfNeeded()
        return max(documentView.frame.height, documentView.fittingSize.height)
    }

    return selectedView.fittingSize.height
}

func scrollSelectedSettingsTabToTop() {
    guard let scrollView = settingsTabView?.selectedTabViewItem?.view as? NSScrollView else {
        return
    }

    (scrollView as? TabScrollView)?.relayoutDocument()
    scrollView.contentView.scroll(to: .zero)
    scrollView.reflectScrolledClipView(scrollView.contentView)
    spacesetsDebugLog("scrolled selected tab to top", category: "Window")
}

func preserveSelectedSettingsTabScrollPosition(restorePasses: Int = 3) {
    guard let tabIdentifier = settingsTabView?.selectedTabViewItem?.identifier as? String,
          let scrollView = settingsTabView?.selectedTabViewItem?.view as? NSScrollView else {
        return
    }

    pendingSettingsScrollTabIdentifier = tabIdentifier
    pendingSettingsScrollOrigin = scrollView.contentView.bounds.origin
    pendingSettingsScrollRestorePasses = restorePasses
    spacesetsDebugLog(
        "preserving settings tab scroll tab=\(tabIdentifier) origin=\(NSStringFromPoint(scrollView.contentView.bounds.origin)) passes=\(restorePasses)",
        category: "Window"
    )
}

@discardableResult
func restorePendingSettingsTabScrollPositionIfNeeded() -> Bool {
    guard pendingSettingsScrollRestorePasses > 0,
          let origin = pendingSettingsScrollOrigin else {
        return false
    }

    guard let tabIdentifier = settingsTabView?.selectedTabViewItem?.identifier as? String,
          tabIdentifier == pendingSettingsScrollTabIdentifier,
          let scrollView = settingsTabView?.selectedTabViewItem?.view as? NSScrollView else {
        clearPendingSettingsTabScrollPosition()
        return false
    }

    restoreSettingsTabScrollPosition(scrollView: scrollView, origin: origin)
    pendingSettingsScrollRestorePasses -= 1
    if pendingSettingsScrollRestorePasses <= 0 {
        clearPendingSettingsTabScrollPosition()
    }
    return true
}

func restoreSettingsTabScrollPosition(scrollView: NSScrollView, origin: NSPoint) {
    (scrollView as? TabScrollView)?.relayoutDocument()
    scrollView.documentView?.layoutSubtreeIfNeeded()

    let documentSize = scrollView.documentView?.bounds.size ?? .zero
    let visibleSize = scrollView.contentView.bounds.size
    let maxX = max(0, documentSize.width - visibleSize.width)
    let maxY = max(0, documentSize.height - visibleSize.height)
    let clampedOrigin = NSPoint(
        x: min(max(origin.x, 0), maxX),
        y: min(max(origin.y, 0), maxY)
    )
    scrollView.contentView.scroll(to: clampedOrigin)
    scrollView.reflectScrolledClipView(scrollView.contentView)
    spacesetsDebugLog(
        "restored settings tab scroll origin=\(NSStringFromPoint(clampedOrigin)) requested=\(NSStringFromPoint(origin)) maxY=\(Int(maxY))",
        category: "Window"
    )
}

func clearPendingSettingsTabScrollPosition() {
    pendingSettingsScrollTabIdentifier = nil
    pendingSettingsScrollOrigin = nil
    pendingSettingsScrollRestorePasses = 0
}

func spacesetsLogAppSwitcherLayout(reason: String) {
    guard switcherAssignmentCandidateGrid != nil,
          switcherAssignmentStack != nil else {
        spacesetsDebugLog("app switcher layout \(reason): controls not ready", category: "Window")
        return
    }

    spacesetsDebugLog(
        "app switcher layout \(reason): gridFrame=\(NSStringFromRect(switcherAssignmentCandidateGrid.frame)) gridBounds=\(NSStringFromRect(switcherAssignmentCandidateGrid.bounds)) assignedFrame=\(NSStringFromRect(switcherAssignmentStack.frame))",
        category: "Window"
    )
}

func makeSettingsTabContent(for tab: SettingsTab) -> NSView {
    switch tab {
    case .collections:
        return makeCollectionsTab()
    case .shortcuts:
        return makeShortcutsTab()
    case .appSwitcher:
        return makeAppSwitcherTab()
    case .settings:
        return makeSettingsTab()
    case .spaces:
        return makeSpacesTab()
    }
}

func makeCollectionsTab() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false

    stack.addArrangedSubview(sectionTitle("Desktop Collections"))

    let contentRow = NSStackView()
    contentRow.orientation = .horizontal
    contentRow.alignment = .top
    contentRow.spacing = 18
    stack.addArrangedSubview(contentRow)

    let collectionStack = NSStackView()
    collectionStack.orientation = .vertical
    collectionStack.alignment = .leading
    collectionStack.spacing = 8

    let controls = NSStackView()
    controls.orientation = .horizontal
    controls.alignment = .centerY
    controls.spacing = 8

    let addButton = NSButton(title: "+", target: self, action: #selector(addConfiguration(_:)))
    addButton.bezelStyle = .rounded
    addButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
    addButton.toolTip = "Add a desktop collection. Uses the next default monitor-owned mapping when available, otherwise copies the selected collection."

    let removeButton = NSButton(title: "-", target: self, action: #selector(removeConfiguration(_:)))
    removeButton.bezelStyle = .rounded
    removeButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
    removeButton.toolTip = "Delete the selected desktop collection."

    let renameButton = SpaceSetsButton(title: "Rename", target: self, action: #selector(renameSelectedCollection(_:)))
    renameButton.bezelStyle = .rounded
    renameButton.toolTip = "Rename the selected desktop collection."

    let refreshButton = NSButton(title: "Rescan Displays", target: self, action: #selector(refreshDisplays(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan connected displays and add missing display rows to every collection."

    let resetButton = NSButton(title: "Reset Desktops", target: self, action: #selector(resetCollectionDesktopNumbers(_:)))
    resetButton.bezelStyle = .rounded
    resetButton.toolTip = "Reset every collection's desktop numbers from the current collection count. With four collections, display one gets 1-4, display two gets 5-8, and so on."

    controls.addArrangedSubview(addButton)
    controls.addArrangedSubview(removeButton)
    controls.addArrangedSubview(renameButton)
    controls.addArrangedSubview(refreshButton)
    controls.addArrangedSubview(resetButton)
    collectionStack.addArrangedSubview(controls)

    collectionStack.addArrangedSubview(makeCollectionTable())
    contentRow.addArrangedSubview(collectionStack)

    let detailStack = NSStackView()
    detailStack.orientation = .vertical
    detailStack.alignment = .leading
    detailStack.spacing = 10
    detailStack.addArrangedSubview(sectionTitle("Selected Collection"))

    monitorStack = NSStackView()
    monitorStack.orientation = .vertical
    monitorStack.alignment = .leading
    monitorStack.spacing = 7
    detailStack.addArrangedSubview(monitorStack)

    let actions = NSStackView()
    actions.orientation = .horizontal
    actions.alignment = .centerY
    actions.spacing = 8

    let saveButton = NSButton(title: "Save", target: self, action: #selector(saveConfiguration(_:)))
    saveButton.bezelStyle = .rounded
    saveButton.toolTip = "Save the selected collection's desktop numbers and the shortcut settings."

    let previousButton = NSButton(title: "Previous", target: self, action: #selector(cyclePreviousCollection(_:)))
    previousButton.bezelStyle = .rounded
    previousButton.toolTip = "Switch to the previous collection using the configured previous shortcut."

    let applyButton = NSButton(title: "Apply", target: self, action: #selector(applyConfiguration(_:)))
    applyButton.bezelStyle = .rounded
    applyButton.keyEquivalent = "\r"
    applyButton.toolTip = "Switch displays to the selected collection without changing the collection order."

    let nextButton = NSButton(title: "Next", target: self, action: #selector(cycleNextCollection(_:)))
    nextButton.bezelStyle = .rounded
    nextButton.toolTip = "Switch to the next collection using the configured next shortcut."

    actions.addArrangedSubview(saveButton)
    actions.addArrangedSubview(previousButton)
    actions.addArrangedSubview(applyButton)
    actions.addArrangedSubview(nextButton)
    detailStack.addArrangedSubview(actions)
    contentRow.addArrangedSubview(detailStack)

    return makeTabContainer(stack)
}

func makeShortcutsTab() -> NSView {
    let stack = makeTabStack()
    stack.addArrangedSubview(sectionTitle("Shortcuts"))
    stack.addArrangedSubview(makeShortcutSection())
    return makeTabContainer(stack)
}

func makeAppSwitcherTab() -> NSView {
    let stack = makeTabStack()
    stack.addArrangedSubview(sectionTitle("App Switcher"))

    let assignmentSection = makeSwitcherAssignmentSection()
    stack.addArrangedSubview(assignmentSection)
    assignmentSection.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    let blocklistSection = makeSwitcherBlocklistSection()
    stack.addArrangedSubview(blocklistSection)
    return makeTabContainer(stack)
}

func makeSettingsTab() -> NSView {
    let stack = makeTabStack()
    stack.addArrangedSubview(sectionTitle("Settings"))

    startAtLoginCheckbox = NSButton(
        checkboxWithTitle: "Start SpaceSets at Login",
        target: self,
        action: #selector(toggleStartAtLogin(_:))
    )
    startAtLoginCheckbox.toolTip = "Add or remove SpaceSets from macOS Login Items."
    stack.addArrangedSubview(startAtLoginCheckbox)

    switcherAutoHighlightCheckbox = NSButton(
        checkboxWithTitle: "Auto Highlight Selected App",
        target: self,
        action: #selector(toggleSwitcherAutoHighlight(_:))
    )
    switcherAutoHighlightCheckbox.state = isSwitcherAutoHighlightEnabled ? .on : .off
    switcherAutoHighlightCheckbox.toolTip = "When enabled, moving through the tab switcher previews the selected app in the background. Off by default."
    stack.addArrangedSubview(switcherAutoHighlightCheckbox)

    switcherApplyCollectionWhileBrowsingCheckbox = NSButton(
        checkboxWithTitle: "Apply Collections While Browsing Switcher",
        target: self,
        action: #selector(toggleSwitcherApplyCollectionWhileBrowsing(_:))
    )
    switcherApplyCollectionWhileBrowsingCheckbox.state = shouldApplySwitcherCollectionWhileBrowsing ? .on : .off
    switcherApplyCollectionWhileBrowsingCheckbox.toolTip = "When enabled, Up and Down in the tab switcher immediately switch desktops. Off by default; otherwise Up and Down only choose a collection until you activate an app."
    stack.addArrangedSubview(switcherApplyCollectionWhileBrowsingCheckbox)

    let everywhereRow = horizontalRow()
    let everywhereLabel = copyableLabel("Everywhere Apps")
    everywhereLabel.widthAnchor.constraint(equalToConstant: 150).isActive = true
    switcherEverywhereAppsDisplayModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    switcherEverywhereAppsDisplayModePopup.widthAnchor.constraint(equalToConstant: 230).isActive = true
    for mode in SwitcherEverywhereAppsDisplayMode.allCases {
        switcherEverywhereAppsDisplayModePopup.addItem(withTitle: mode.title)
        switcherEverywhereAppsDisplayModePopup.lastItem?.representedObject = mode.rawValue
    }
    switcherEverywhereAppsDisplayModePopup.target = self
    switcherEverywhereAppsDisplayModePopup.action = #selector(changeSwitcherEverywhereAppsDisplayMode(_:))
    switcherEverywhereAppsDisplayModePopup.selectItem(withTitle: currentSwitcherEverywhereAppsDisplayMode.title)
    switcherEverywhereAppsDisplayModePopup.toolTip = "Choose whether apps assigned to Every Collection are hidden, repeated in normal rows, or shown as a separate top row in the tab switcher."
    everywhereRow.addArrangedSubview(everywhereLabel)
    everywhereRow.addArrangedSubview(switcherEverywhereAppsDisplayModePopup)
    stack.addArrangedSubview(everywhereRow)

    switcherReopenRunningAppsWithoutWindowsCheckbox = NSButton(
        checkboxWithTitle: "Reopen Running Apps Without Visible Windows",
        target: self,
        action: #selector(toggleSwitcherReopenRunningAppsWithoutWindows(_:))
    )
    switcherReopenRunningAppsWithoutWindowsCheckbox.state = shouldReopenRunningAppsWithoutWindows ? .on : .off
    switcherReopenRunningAppsWithoutWindowsCheckbox.toolTip = "When enabled, selecting a running app with no visible normal window sends an open/reopen request instead of only activating it. On by default."
    stack.addArrangedSubview(switcherReopenRunningAppsWithoutWindowsCheckbox)

    let restartButton = NSButton(title: "Restart SpaceSets", target: self, action: #selector(restartSpaceSets(_:)))
    restartButton.bezelStyle = .rounded
    restartButton.toolTip = "Quit and reopen SpaceSets. Useful after local development builds."
    stack.addArrangedSubview(restartButton)

    stack.addArrangedSubview(sectionTitle("Diagnostics"))
    let logPath = copyableLabel(SpaceSetsDebugLog.shared.url.path)
    logPath.font = .systemFont(ofSize: 11)
    logPath.textColor = .secondaryLabelColor
    logPath.lineBreakMode = .byTruncatingMiddle
    logPath.maximumNumberOfLines = 2
    stack.addArrangedSubview(logPath)

    let diagnosticsRow = horizontalRow()
    let copyLogButton = SpaceSetsButton(title: "Copy Debug Log", target: self, action: #selector(copyDebugLog(_:)))
    copyLogButton.bezelStyle = .rounded
    copyLogButton.toolTip = "Copy SpaceSets debug.log to the clipboard."
    let revealLogButton = SpaceSetsButton(title: "Reveal Debug Log", target: self, action: #selector(revealDebugLog(_:)))
    revealLogButton.bezelStyle = .rounded
    revealLogButton.toolTip = "Open Finder at the SpaceSets debug.log file."
    let clearLogButton = SpaceSetsButton(title: "Clear Debug Log", target: self, action: #selector(clearDebugLog(_:)))
    clearLogButton.bezelStyle = .rounded
    clearLogButton.toolTip = "Clear the SpaceSets debug.log file."
    diagnosticsRow.addArrangedSubview(copyLogButton)
    diagnosticsRow.addArrangedSubview(revealLogButton)
    diagnosticsRow.addArrangedSubview(clearLogButton)
    stack.addArrangedSubview(diagnosticsRow)

    return makeTabContainer(stack)
}

func makeCollectionTable() -> NSView {
    collectionTableView = NSTableView()
    collectionTableView.delegate = self
    collectionTableView.dataSource = self
    collectionTableView.allowsMultipleSelection = false
    collectionTableView.usesAlternatingRowBackgroundColors = true
    collectionTableView.rowHeight = 26
    collectionTableView.registerForDraggedTypes([Self.collectionPasteboardType])
    collectionTableView.setDraggingSourceOperationMask(.move, forLocal: true)
    collectionTableView.target = self
    collectionTableView.doubleAction = #selector(editSelectedCollectionName(_:))

    let nameColumn = NSTableColumn(identifier: Self.collectionNameColumnID)
    nameColumn.title = "Name"
    nameColumn.width = 170
    nameColumn.minWidth = 130
    collectionTableView.addTableColumn(nameColumn)

    let desktopsColumn = NSTableColumn(identifier: Self.collectionDesktopsColumnID)
    desktopsColumn.title = "Desktops"
    desktopsColumn.width = 110
    desktopsColumn.minWidth = 90
    collectionTableView.addTableColumn(desktopsColumn)

    let scrollView = NSScrollView()
    scrollView.documentView = collectionTableView
    scrollView.hasVerticalScroller = true
    scrollView.borderType = .bezelBorder
    scrollView.widthAnchor.constraint(equalToConstant: 310).isActive = true
    scrollView.heightAnchor.constraint(equalToConstant: 310).isActive = true
    return scrollView
}

func makeShortcutSection() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7

    let previousRow = horizontalRow()
    previousShortcutField = shortcutField()
    previousShortcutField.toolTip = "Click, then press the shortcut that should switch to the previous collection."
    previousShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    previousShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    previousShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setShortcut(shortcut, forPrevious: true) ?? false
    }
    previousRow.addArrangedSubview(formLabel("Previous"))
    previousRow.addArrangedSubview(previousShortcutField)
    stack.addArrangedSubview(previousRow)

    let nextRow = horizontalRow()
    nextShortcutField = shortcutField()
    nextShortcutField.toolTip = "Click, then press the shortcut that should switch to the next collection."
    nextShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    nextShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    nextShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setShortcut(shortcut, forPrevious: false) ?? false
    }
    nextRow.addArrangedSubview(formLabel("Next"))
    nextRow.addArrangedSubview(nextShortcutField)
    stack.addArrangedSubview(nextRow)

    let showRow = horizontalRow()
    showShortcutField = shortcutField()
    showShortcutField.toolTip = "Click, then press the shortcut that should show or hide the SpaceSets window."
    showShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    showShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    showShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setShowShortcut(shortcut) ?? false
    }
    showRow.addArrangedSubview(formLabel("Show App"))
    showRow.addArrangedSubview(showShortcutField)
    stack.addArrangedSubview(showRow)

    let restoreRow = horizontalRow()
    restoreShortcutField = shortcutField()
    restoreShortcutField.toolTip = "Click, then press the shortcut that should restore the selected collection's assigned desktops."
    restoreShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    restoreShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    restoreShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setRestoreShortcut(shortcut) ?? false
    }
    restoreRow.addArrangedSubview(formLabel("Restore"))
    restoreRow.addArrangedSubview(restoreShortcutField)
    stack.addArrangedSubview(restoreRow)

    let switcherRow = horizontalRow()
    windowSwitcherShortcutField = shortcutField()
    windowSwitcherShortcutField.toolTip = "Click, then press the shortcut that should open the SpaceSets window switcher."
    windowSwitcherShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    windowSwitcherShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    windowSwitcherShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setWindowSwitcherShortcut(shortcut) ?? false
    }
    switcherRow.addArrangedSubview(formLabel("Switcher"))
    switcherRow.addArrangedSubview(windowSwitcherShortcutField)
    stack.addArrangedSubview(switcherRow)

    let nativeRow = horizontalRow()
    nativeCommandTabShortcutField = shortcutField()
    nativeCommandTabShortcutField.toolTip = "Stored for a future native Cmd+Tab replacement. This shortcut is configurable but not active yet."
    nativeCommandTabShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    nativeCommandTabShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    nativeCommandTabShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setNativeCommandTabShortcut(shortcut) ?? false
    }
    nativeRow.addArrangedSubview(formLabel("Old Cmd+Tab"))
    nativeRow.addArrangedSubview(nativeCommandTabShortcutField)
    stack.addArrangedSubview(nativeRow)

    return stack
}

func makeSwitcherBlocklistSection() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7

    stack.addArrangedSubview(sectionTitle("Hidden Switcher Apps"))

    let pickerRow = horizontalRow()
    switcherBlocklistPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    switcherBlocklistPopup.widthAnchor.constraint(equalToConstant: 250).isActive = true
    switcherBlocklistPopup.toolTip = "Choose one of the currently visible switcher apps to hide from the SpaceSets app switcher."

    switcherBlocklistAddButton = NSButton(title: "Hide App", target: self, action: #selector(addSelectedSwitcherBlockedApp(_:)))
    switcherBlocklistAddButton.bezelStyle = .rounded
    switcherBlocklistAddButton.toolTip = "Add the selected app to the switcher blocklist."

    let refreshButton = NSButton(title: "Refresh Apps", target: self, action: #selector(refreshSwitcherBlocklistOptions(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan the apps currently available to the SpaceSets switcher."

    pickerRow.addArrangedSubview(switcherBlocklistPopup)
    pickerRow.addArrangedSubview(switcherBlocklistAddButton)
    pickerRow.addArrangedSubview(refreshButton)
    stack.addArrangedSubview(pickerRow)

    switcherBlocklistStack = NSStackView()
    switcherBlocklistStack.orientation = .vertical
    switcherBlocklistStack.alignment = .leading
    switcherBlocklistStack.spacing = 4
    stack.addArrangedSubview(switcherBlocklistStack)

    return stack
}

func makeSwitcherAssignmentSection() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7
    stack.translatesAutoresizingMaskIntoConstraints = false

    stack.addArrangedSubview(sectionTitle("Switcher App Collections"))

    let controlsRow = horizontalRow()
    switcherAssignmentToggleAllButton = NSButton(title: "Toggle All", target: self, action: #selector(toggleAllSwitcherAssignmentCollections(_:)))
    switcherAssignmentToggleAllButton.bezelStyle = .rounded
    switcherAssignmentToggleAllButton.toolTip = "Toggle all collection targets for the next app you add. If Every Collection is checked, it takes precedence."

    switcherAssignmentAddHighlightedButton = NSButton(title: "Add Highlighted", target: self, action: #selector(addHighlightedSwitcherAssignmentApps(_:)))
    switcherAssignmentAddHighlightedButton.bezelStyle = .rounded
    switcherAssignmentAddHighlightedButton.toolTip = "Add all highlighted apps to the checked collection targets."

    switcherAssignmentClearHighlightsButton = NSButton(title: "Clear Highlights", target: self, action: #selector(clearHighlightedSwitcherAssignmentApps(_:)))
    switcherAssignmentClearHighlightsButton.bezelStyle = .rounded
    switcherAssignmentClearHighlightsButton.toolTip = "Remove all app highlights in this section."

    let refreshButton = NSButton(title: "Refresh Apps", target: self, action: #selector(refreshSwitcherAssignmentOptions(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan currently running apps available for switcher collection assignment."

    controlsRow.addArrangedSubview(switcherAssignmentToggleAllButton)
    controlsRow.addArrangedSubview(switcherAssignmentAddHighlightedButton)
    controlsRow.addArrangedSubview(switcherAssignmentClearHighlightsButton)
    controlsRow.addArrangedSubview(refreshButton)
    stack.addArrangedSubview(controlsRow)

    switcherAssignmentCollectionStack = NSStackView()
    switcherAssignmentCollectionStack.orientation = .horizontal
    switcherAssignmentCollectionStack.alignment = .centerY
    switcherAssignmentCollectionStack.spacing = 10
    stack.addArrangedSubview(switcherAssignmentCollectionStack)

    switcherAssignmentCandidateGrid = SwitcherAppGridView()
    switcherAssignmentCandidateGrid.emptyMessage = "No running apps available."
    stack.addArrangedSubview(switcherAssignmentCandidateGrid)
    switcherAssignmentCandidateGrid.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    switcherAssignmentStack = NSStackView()
    switcherAssignmentStack.orientation = .vertical
    switcherAssignmentStack.alignment = .leading
    switcherAssignmentStack.spacing = 12
    stack.addArrangedSubview(switcherAssignmentStack)
    switcherAssignmentStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    return stack
}

}
