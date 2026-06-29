import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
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
    guard startAtLoginMenuItem != nil else {
        return
    }

    guard #available(macOS 13.0, *) else {
        startAtLoginMenuItem.title = "Start at Login Unavailable"
        startAtLoginMenuItem.isEnabled = false
        return
    }

    startAtLoginMenuItem.isEnabled = true
    switch SMAppService.mainApp.status {
    case .enabled:
        startAtLoginMenuItem.title = "Disable Start at Login"
    case .requiresApproval:
        startAtLoginMenuItem.title = "Start at Login Requires Approval"
    default:
        startAtLoginMenuItem.title = "Enable Start at Login"
    }
}

}
