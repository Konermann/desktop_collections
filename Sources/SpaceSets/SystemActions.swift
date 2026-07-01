import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

final class SystemController: NSObject {
private unowned let app: AppCoordinator

init(app: AppCoordinator) {
    self.app = app
}

@objc func copyDebugLog(_ sender: Any?) {
    let log = SpaceSetsDebugLog.shared.read()
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(log, forType: .string)
    app.setStatus(log.isEmpty ? "Debug log is empty." : "Copied debug log.")
}

@objc func revealDebugLog(_ sender: Any?) {
    let url = SpaceSetsDebugLog.shared.url
    SpaceSetsDebugLog.shared.append("revealing debug log at \(url.path)", category: "Diagnostics")
    NSWorkspace.shared.activateFileViewerSelecting([url])
}

@objc func clearDebugLog(_ sender: Any?) {
    SpaceSetsDebugLog.shared.clear()
    app.setStatus("Cleared debug log.")
}

func ensureStartAtLoginEnabled() {
    guard #available(macOS 13.0, *) else {
        return
    }

    switch SMAppService.mainApp.status {
    case .enabled:
        break
    case .requiresApproval:
        app.setStatus("Approve SpaceSets in System Settings > General > Login Items.", isError: true)
    default:
        do {
            try SMAppService.mainApp.register()
        } catch {
            app.setStatus("Could not add SpaceSets to Login Items: \(error.localizedDescription)", isError: true)
        }
    }

    refreshStartAtLoginMenuItem()
}

@objc func toggleStartAtLogin(_ sender: Any?) {
    guard #available(macOS 13.0, *) else {
        app.setStatus("Start at Login requires macOS 13 or newer.", isError: true)
        return
    }

    do {
        if SMAppService.mainApp.status == .enabled {
            try SMAppService.mainApp.unregister()
            app.setStatus("Removed SpaceSets from Login Items.")
        } else {
            try SMAppService.mainApp.register()
            app.setStatus("Added SpaceSets to Login Items.")
        }
    } catch {
        app.setStatus(error.localizedDescription, isError: true)
    }

    refreshStartAtLoginMenuItem()
}

func refreshStartAtLoginMenuItem() {
    guard app.settingsUI.startAtLoginMenuItem != nil || app.settingsUI.startAtLoginCheckbox != nil else {
        return
    }

    guard #available(macOS 13.0, *) else {
        app.settingsUI.startAtLoginMenuItem?.title = "Start at Login Unavailable"
        app.settingsUI.startAtLoginMenuItem?.isEnabled = false
        app.settingsUI.startAtLoginCheckbox?.isEnabled = false
        app.settingsUI.startAtLoginCheckbox?.state = .off
        return
    }

    app.settingsUI.startAtLoginMenuItem?.isEnabled = true
    app.settingsUI.startAtLoginCheckbox?.isEnabled = true
    switch SMAppService.mainApp.status {
    case .enabled:
        app.settingsUI.startAtLoginMenuItem?.title = "Disable Start at Login"
        app.settingsUI.startAtLoginCheckbox?.state = .on
        app.settingsUI.startAtLoginCheckbox?.toolTip = "Remove SpaceSets from macOS Login Items."
    case .requiresApproval:
        app.settingsUI.startAtLoginMenuItem?.title = "Start at Login Requires Approval"
        app.settingsUI.startAtLoginCheckbox?.state = .off
        app.settingsUI.startAtLoginCheckbox?.toolTip = "Approve SpaceSets in System Settings > General > Login Items."
    default:
        app.settingsUI.startAtLoginMenuItem?.title = "Enable Start at Login"
        app.settingsUI.startAtLoginCheckbox?.state = .off
        app.settingsUI.startAtLoginCheckbox?.toolTip = "Add SpaceSets to macOS Login Items."
    }
}

@objc func restartSpaceSets(_ sender: Any?) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = ["-n", Bundle.main.bundleURL.path]

    do {
        try process.run()
        NSApp.terminate(nil)
    } catch {
        app.setStatus("Could not restart SpaceSets: \(error.localizedDescription)", isError: true)
    }
}

}
