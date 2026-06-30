import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement
import SwiftUI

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

    selectedSettingsTabValue = .collections
    settingsWindowModel.selectedTab = selectedSettingsTabValue
    settingsWindowModel.onSelectionChanged = { [weak self] tab in
        self?.handleSettingsTabSelection(tab)
    }
    settingsTabContentViews.removeAll()
    profiler.measure("build_tab_cache") {
        for tab in SettingsTab.allCases {
            _ = ensureSettingsTabContent(for: tab)
        }
    }

    let rootView = SpaceSetsSettingsRootView(
        model: settingsWindowModel,
        contentProvider: self
    )
    let hostingView = NSHostingView(rootView: rootView)
    hostingView.translatesAutoresizingMaskIntoConstraints = false
    window.contentView = hostingView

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
    guard selectedSettingsTab() == .appSwitcher,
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
    guard selectedSettingsTab() == .collections,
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

func settingsContentView(for tab: SettingsTab) -> NSView {
    ensureSettingsTabContent(for: tab)
}

func ensureSettingsTabContent(for tab: SettingsTab) -> NSView {
    if let view = settingsTabContentViews[tab] {
        return view
    }

    let view = SpaceSetsProfiler.measure(
        "SettingsWindow.buildTab",
        thresholdMs: 5,
        metadata: "tab=\(tab.rawValue)"
    ) {
        makeSettingsTabContent(for: tab)
    }
    view.autoresizingMask = [.width, .height]
    settingsTabContentViews[tab] = view
    return view
}

func selectedSettingsTab() -> SettingsTab? {
    selectedSettingsTabValue
}

func isSelectedSettingsTab(_ tab: SettingsTab) -> Bool {
    selectedSettingsTab() == tab
}

func refreshSelectedSettingsTabControls() {
    guard let selectedTab = selectedSettingsTab() else {
        return
    }
    _ = ensureSettingsTabContent(for: selectedTab)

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

func handleSettingsTabSelection(_ selectedTab: SettingsTab) {
    guard !isCalculatingSettingsWindowSize else {
        return
    }

    selectedSettingsTabValue = selectedTab
    _ = ensureSettingsTabContent(for: selectedTab)
    spacesetsDebugLog("selected settings tab \(selectedTab.title)", category: "Window")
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
    for view in settingsTabContentViews.values {
        (view as? TabScrollView)?.relayoutDocument()
    }
}

func resizeSettingsTabItemViewsToContentRect() {
    let fallbackWidth = max((window?.contentView?.bounds.width ?? 980) - 44, 856)
    let fallbackHeight = max((window?.contentView?.bounds.height ?? 720) - 120, 560)
    let contentRect = NSRect(x: 0, y: 0, width: fallbackWidth, height: fallbackHeight)
    for (tab, view) in settingsTabContentViews where view.superview == nil && view.frame.size != contentRect.size {
        spacesetsDebugLog(
            "resizing cached SwiftUI tab \(tab.title) from=\(NSStringFromRect(view.frame)) to=\(NSStringFromRect(contentRect))",
            category: "Window"
        )
        view.frame = contentRect
        view.autoresizingMask = [.width, .height]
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
          let contentView = window.contentView else {
        profileResult = "result=missing_controls"
        return
    }

    let selectedTab = selectedSettingsTab()
    isCalculatingSettingsWindowSize = true
    defer {
        isCalculatingSettingsWindowSize = false
        scrollSelectedSettingsTabToTop()
    }

    profiler.measure("initial_layout") {
        contentView.layoutSubtreeIfNeeded()
    }

    let contentWidth = max(contentView.bounds.width, window.minSize.width)
    let tabContentHeight = profiler.measure("simulate_tab_heights") {
        resizeSettingsTabItemViewsToContentRect()
        return simulatedSettingsTabContentHeight()
    }
    var desiredContentHeight = max(window.minSize.height, ceil(tabContentHeight + 120))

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
        "calculated SwiftUI settings window contentHeight=\(Int(desiredContentHeight)) maxTabContent=\(Int(tabContentHeight)) selectedTab=\(selectedTab?.rawValue ?? "<none>")",
        category: "Window"
    )
    profileResult = "result=ok contentHeight=\(Int(desiredContentHeight)) maxTabContent=\(Int(tabContentHeight))"
}

func simulatedSettingsTabContentHeight() -> CGFloat {
    var maxHeight: CGFloat = 0
    for tab in SettingsTab.allCases {
        let profiler = SpaceSetsProfiler(
            "SettingsWindow.simulateTabHeight",
            metadata: "tab=\"\(tab.title)\""
        )
        let height = profiler.measure("measure_tab") {
            let view = ensureSettingsTabContent(for: tab)
            (view as? TabScrollView)?.relayoutDocument()
            view.layoutSubtreeIfNeeded()
            return selectedSettingsTabContentHeight(view)
        }
        profiler.end("result=ok height=\(Int(height))")
        spacesetsDebugLog("simulated tab \(tab.title) contentHeight=\(Int(height))", category: "Window")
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
    guard let scrollView = selectedSettingsTabScrollView() else {
        return
    }

    (scrollView as? TabScrollView)?.relayoutDocument()
    scrollView.contentView.scroll(to: .zero)
    scrollView.reflectScrolledClipView(scrollView.contentView)
    spacesetsDebugLog("scrolled selected tab to top", category: "Window")
}

func preserveSelectedSettingsTabScrollPosition(restorePasses: Int = 3) {
    guard let tabIdentifier = selectedSettingsTab()?.rawValue,
          let scrollView = selectedSettingsTabScrollView() else {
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

    guard let tabIdentifier = selectedSettingsTab()?.rawValue,
          tabIdentifier == pendingSettingsScrollTabIdentifier,
          let scrollView = selectedSettingsTabScrollView() else {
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

func selectedSettingsTabScrollView() -> NSScrollView? {
    guard let selectedTab = selectedSettingsTab() else {
        return nil
    }
    return ensureSettingsTabContent(for: selectedTab) as? NSScrollView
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

    startAtLoginCheckbox = settingsSwitch(target: self, action: #selector(toggleStartAtLogin(_:)))
    stack.addArrangedSubview(switchRow(
        "Start SpaceSets at Login",
        switchControl: startAtLoginCheckbox,
        toolTip: "Add or remove SpaceSets from macOS Login Items."
    ))

    switcherAutoHighlightCheckbox = settingsSwitch(target: self, action: #selector(toggleSwitcherAutoHighlight(_:)))
    switcherAutoHighlightCheckbox.state = isSwitcherAutoHighlightEnabled ? .on : .off
    stack.addArrangedSubview(switchRow(
        "Auto Highlight Selected App",
        switchControl: switcherAutoHighlightCheckbox,
        toolTip: "When enabled, moving through the tab switcher previews the selected app in the background. Off by default."
    ))

    switcherApplyCollectionWhileBrowsingCheckbox = settingsSwitch(
        target: self,
        action: #selector(toggleSwitcherApplyCollectionWhileBrowsing(_:))
    )
    switcherApplyCollectionWhileBrowsingCheckbox.state = shouldApplySwitcherCollectionWhileBrowsing ? .on : .off
    stack.addArrangedSubview(switchRow(
        "Apply Collections While Browsing Switcher",
        switchControl: switcherApplyCollectionWhileBrowsingCheckbox,
        toolTip: "When enabled, Up and Down in the tab switcher immediately switch desktops. Off by default; otherwise Up and Down only choose a collection until you activate an app."
    ))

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

    switcherReopenRunningAppsWithoutWindowsCheckbox = settingsSwitch(
        target: self,
        action: #selector(toggleSwitcherReopenRunningAppsWithoutWindows(_:))
    )
    switcherReopenRunningAppsWithoutWindowsCheckbox.state = shouldReopenRunningAppsWithoutWindows ? .on : .off
    stack.addArrangedSubview(switchRow(
        "Reopen Running Apps Without Visible Windows",
        switchControl: switcherReopenRunningAppsWithoutWindowsCheckbox,
        toolTip: "When enabled, selecting a running app with no visible normal window sends an open/reopen request instead of only activating it. On by default."
    ))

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
