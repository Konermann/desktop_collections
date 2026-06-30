import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
func refocusSwitcherPanel() {
    guard let panel = switcherPanel,
          panel.isVisible else {
        return
    }

    NSApp.activate(ignoringOtherApps: true)
    panel.orderFrontRegardless()
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(panel.contentView)
}

func activateSelectedSwitcherItem() {
    guard switcherItems.indices.contains(selectedSwitcherIndex) else {
        hideWindowSwitcher(restoreFocus: true)
        return
    }

    activateSwitcherItem(at: selectedSwitcherIndex)
}

func activateSwitcherItem(at index: Int) {
    guard switcherItems.indices.contains(index) else {
        hideWindowSwitcher(restoreFocus: true)
        return
    }

    selectedSwitcherIndex = index
    let item = switcherItems[selectedSwitcherIndex]
    let collectionIndex = selectedSwitcherCollectionIndex
    hideWindowSwitcher(restoreFocus: false)
    let didApplyCollection = applySwitcherCollectionIfNeeded(at: collectionIndex)
    let activate = { [weak self, item] in
        guard let self else {
            return
        }
        if self.activateSwitcherItem(item, updateStatusOnFailure: true) {
            self.markSwitcherItemUsed(item)
        }
    }
    if didApplyCollection {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: activate)
    } else {
        activate()
    }
}

func applySwitcherCollectionIfNeeded(at index: Int) -> Bool {
    guard switcherRows.indices.contains(index) else {
        return false
    }

    let row = switcherRows[index]
    guard !row.isEverywhereRow else {
        return false
    }
    guard settings.configurations.indices.contains(row.configurationIndex) else {
        return false
    }

    let configuration = settings.configurations[row.configurationIndex]
    guard settings.selectedConfigurationID != configuration.id else {
        return false
    }

    settings.selectedConfigurationID = configuration.id
    saveSettings()
    refreshAll()
    apply(configuration: configuration)
    return true
}

@discardableResult
func activateSwitcherItem(_ item: SwitcherItem, updateStatusOnFailure: Bool = false) -> Bool {
    if let application = item.application {
        if shouldReopenRunningAppsWithoutWindows,
           !switcherApplicationHasVisibleNormalWindow(application),
           item.launchURL != nil {
            spacesetsDebugLog(
                "reopening running app without visible windows name=\(item.name) pid=\(application.processIdentifier)",
                category: "Switcher"
            )
            if openSwitcherItem(item, updateStatusOnFailure: false) {
                return true
            }
        }

        return activateApplicationForSwitcher(application, updateStatusOnFailure: updateStatusOnFailure)
    }

    return openSwitcherItem(item, updateStatusOnFailure: updateStatusOnFailure)
}

@discardableResult
func openSwitcherItem(_ item: SwitcherItem, updateStatusOnFailure: Bool = false) -> Bool {
    guard let launchURL = item.launchURL else {
        if updateStatusOnFailure {
            setStatus("Could not find \(item.name) to launch.", isError: true)
        }
        return false
    }

    if launchURL.pathExtension == "app" {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: launchURL, configuration: configuration) { [weak self, item] application, error in
            DispatchQueue.main.async {
                if let application {
                    self?.markApplicationUsed(application)
                    self?.markSwitcherItemUsed(item)
                } else if let error {
                    self?.setStatus("Could not launch \(item.name): \(error.localizedDescription)", isError: true)
                }
            }
        }
        return true
    }

    let opened = NSWorkspace.shared.open(launchURL)
    if !opened && updateStatusOnFailure {
        setStatus("Could not launch \(item.name).", isError: true)
    }
    return opened
}

func switcherApplicationHasVisibleNormalWindow(_ application: NSRunningApplication) -> Bool {
    switcherActivationService.applicationHasVisibleNormalWindow(application)
}

func markApplicationUsed(_ application: NSRunningApplication) {
    guard let key = usageKey(for: application) else {
        return
    }
    appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
}

func markSwitcherItemUsed(_ item: SwitcherItem) {
    if let application = item.application {
        markApplicationUsed(application)
    }

    guard let key = usageKey(for: item) else {
        return
    }
    appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
}

func hideWindowSwitcher(restoreFocus: Bool = true) {
    switcherPanel?.orderOut(nil)
    isSwitcherPreviewActivation = false
    switcherPreviewedApplication = nil
    switcherSession.inputController.removeMonitors()

    if restoreFocus {
        restoreSwitcherAppOrderSnapshot()
        if let switcherPreviousApplication,
           !switcherPreviousApplication.isTerminated {
            switcherPreviousApplication.activate(options: [])
        }
    }

    switcherPreviousApplication = nil
    switcherAppOrderSnapshot.removeAll()
    returnSwitcherCollectionIndexBeforeEverywhere = nil
    wasSwitcherCommandModifierDown = false
    wasSwitcherOptionModifierDown = false
}
}
