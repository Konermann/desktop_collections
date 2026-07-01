import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement
import SwiftUI

extension AppCoordinator {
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
    for view in settingsUI.settingsWindowController.contentViews.values {
        (view as? TabScrollView)?.relayoutDocument()
    }
}

func resizeSettingsTabItemViewsToContentRect() {
    let fallbackWidth = max((window?.contentView?.bounds.width ?? 980) - 44, 856)
    let fallbackHeight = max((window?.contentView?.bounds.height ?? 720) - 120, 560)
    let contentRect = NSRect(x: 0, y: 0, width: fallbackWidth, height: fallbackHeight)
    for (tab, view) in settingsUI.settingsWindowController.contentViews where view.superview == nil && view.frame.size != contentRect.size {
        spacesetsDebugLog(
            "resizing cached SwiftUI tab \(tab.title) from=\(NSStringFromRect(view.frame)) to=\(NSStringFromRect(contentRect))",
            category: "Window"
        )
        view.frame = contentRect
        view.autoresizingMask = [.width, .height]
    }
}

func calculateInitialSettingsWindowSizeIfNeeded() {
    guard !settingsUI.settingsWindowDidCalculateInitialSize else {
        return
    }

    settingsUI.settingsWindowDidCalculateInitialSize = true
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
    settingsUI.isCalculatingSettingsWindowSize = true
    defer {
        settingsUI.isCalculatingSettingsWindowSize = false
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

    settingsUI.pendingSettingsScrollTabIdentifier = tabIdentifier
    settingsUI.pendingSettingsScrollOrigin = scrollView.contentView.bounds.origin
    settingsUI.pendingSettingsScrollRestorePasses = restorePasses
    spacesetsDebugLog(
        "preserving settings tab scroll tab=\(tabIdentifier) origin=\(NSStringFromPoint(scrollView.contentView.bounds.origin)) passes=\(restorePasses)",
        category: "Window"
    )
}

@discardableResult
func restorePendingSettingsTabScrollPositionIfNeeded() -> Bool {
    guard settingsUI.pendingSettingsScrollRestorePasses > 0,
          let origin = settingsUI.pendingSettingsScrollOrigin else {
        return false
    }

    guard let tabIdentifier = selectedSettingsTab()?.rawValue,
          tabIdentifier == settingsUI.pendingSettingsScrollTabIdentifier,
          let scrollView = selectedSettingsTabScrollView() else {
        clearPendingSettingsTabScrollPosition()
        return false
    }

    restoreSettingsTabScrollPosition(scrollView: scrollView, origin: origin)
    settingsUI.pendingSettingsScrollRestorePasses -= 1
    if settingsUI.pendingSettingsScrollRestorePasses <= 0 {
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
    settingsUI.pendingSettingsScrollTabIdentifier = nil
    settingsUI.pendingSettingsScrollOrigin = nil
    settingsUI.pendingSettingsScrollRestorePasses = 0
}

func spacesetsLogAppSwitcherLayout(reason: String) {
    guard settingsUI.appSwitcher.assignmentCandidateGrid != nil,
          settingsUI.appSwitcher.assignmentStack != nil else {
        spacesetsDebugLog("app switcher layout \(reason): controls not ready", category: "Window")
        return
    }

    spacesetsDebugLog(
        "app switcher layout \(reason): gridFrame=\(NSStringFromRect(settingsUI.appSwitcher.assignmentCandidateGrid.frame)) gridBounds=\(NSStringFromRect(settingsUI.appSwitcher.assignmentCandidateGrid.bounds)) assignedFrame=\(NSStringFromRect(settingsUI.appSwitcher.assignmentStack.frame))",
        category: "Window"
    )
}
}
