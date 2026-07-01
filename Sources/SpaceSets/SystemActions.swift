import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
@objc func copyDebugLog(_ sender: Any?) {
    let log = SpaceSetsDebugLog.shared.read()
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(log, forType: .string)
    setStatus(log.isEmpty ? "Debug log is empty." : "Copied debug log.")
}

@objc func revealDebugLog(_ sender: Any?) {
    let url = SpaceSetsDebugLog.shared.url
    SpaceSetsDebugLog.shared.append("revealing debug log at \(url.path)", category: "Diagnostics")
    NSWorkspace.shared.activateFileViewerSelecting([url])
}

@objc func clearDebugLog(_ sender: Any?) {
    SpaceSetsDebugLog.shared.clear()
    setStatus("Cleared debug log.")
}

func ensureStartAtLoginEnabled() {
    guard #available(macOS 13.0, *) else {
        return
    }

    switch SMAppService.mainApp.status {
    case .enabled:
        break
    case .requiresApproval:
        setStatus("Approve SpaceSets in System Settings > General > Login Items.", isError: true)
    default:
        do {
            try SMAppService.mainApp.register()
        } catch {
            setStatus("Could not add SpaceSets to Login Items: \(error.localizedDescription)", isError: true)
        }
    }

    refreshStartAtLoginMenuItem()
}

@objc func toggleStartAtLogin(_ sender: Any?) {
    guard #available(macOS 13.0, *) else {
        setStatus("Start at Login requires macOS 13 or newer.", isError: true)
        return
    }

    do {
        if SMAppService.mainApp.status == .enabled {
            try SMAppService.mainApp.unregister()
            setStatus("Removed SpaceSets from Login Items.")
        } else {
            try SMAppService.mainApp.register()
            setStatus("Added SpaceSets to Login Items.")
        }
    } catch {
        setStatus(error.localizedDescription, isError: true)
    }

    refreshStartAtLoginMenuItem()
}

func refreshStartAtLoginMenuItem() {
    guard settingsUI.startAtLoginMenuItem != nil || settingsUI.startAtLoginCheckbox != nil else {
        return
    }

    guard #available(macOS 13.0, *) else {
        settingsUI.startAtLoginMenuItem?.title = "Start at Login Unavailable"
        settingsUI.startAtLoginMenuItem?.isEnabled = false
        settingsUI.startAtLoginCheckbox?.isEnabled = false
        settingsUI.startAtLoginCheckbox?.state = .off
        return
    }

    settingsUI.startAtLoginMenuItem?.isEnabled = true
    settingsUI.startAtLoginCheckbox?.isEnabled = true
    switch SMAppService.mainApp.status {
    case .enabled:
        settingsUI.startAtLoginMenuItem?.title = "Disable Start at Login"
        settingsUI.startAtLoginCheckbox?.state = .on
        settingsUI.startAtLoginCheckbox?.toolTip = "Remove SpaceSets from macOS Login Items."
    case .requiresApproval:
        settingsUI.startAtLoginMenuItem?.title = "Start at Login Requires Approval"
        settingsUI.startAtLoginCheckbox?.state = .off
        settingsUI.startAtLoginCheckbox?.toolTip = "Approve SpaceSets in System Settings > General > Login Items."
    default:
        settingsUI.startAtLoginMenuItem?.title = "Enable Start at Login"
        settingsUI.startAtLoginCheckbox?.state = .off
        settingsUI.startAtLoginCheckbox?.toolTip = "Add SpaceSets to macOS Login Items."
    }
}

}
