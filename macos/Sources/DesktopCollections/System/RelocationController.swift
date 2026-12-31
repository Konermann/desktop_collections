import AppKit

/// Offers to move the app into Applications if it was opened elsewhere.
final class RelocationController {
    private let relocation: Relocation

    init(relocation: Relocation = Relocation()) {
        self.relocation = relocation
    }

    /// Asks before the app does anything else.
    /// - Returns: Whether the copy in Applications takes over, and this one ends.
    func handOver() -> Bool {
        guard !CommandLine.arguments.contains(Relocation.argument), relocation.isNeeded else {
            return false
        }
        do {
            switch relocation.nextStep {
            case .open(let installed):
                try open(installed)
            case .move(let target, let old):
                guard askToMove(replacing: old) else {
                    return false
                }
                try quitOtherCopies()
                try relocation.move(to: target)
                try start(target, updatedFrom: old)
            }
            return true
        } catch {
            desktopCollectionsDebugLog("could not move to Applications error=\(error.localizedDescription)", category: "Lifecycle")
            let alert = NSAlert()
            alert.messageText = "Desktop Collections could not be moved"
            alert.informativeText = "\(error.localizedDescription) You can also drag it into Applications."
            _ = ask(alert)
            return false
        }
    }

    private func askToMove(replacing old: String?) -> Bool {
        let alert = NSAlert()
        if let old {
            alert.messageText = "Update Desktop Collections to \(relocation.version ?? "this version")?"
            alert.informativeText = "Applications has version \(old). Your collections and settings stay as they are."
        } else {
            alert.messageText = "Move Desktop Collections to Applications?"
            alert.informativeText = "From there, it can update itself and start when you log in."
        }
        alert.addButton(withTitle: old == nil ? "Move to Applications" : "Update")
        alert.addButton(withTitle: "Not Now").keyEquivalent = "\u{1b}"
        return ask(alert)
    }

    private func ask(_ alert: NSAlert) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private var otherCopies: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != .current && !$0.isTerminated }
    }

    private func quitOtherCopies() throws {
        let copies = otherCopies, end = Date().addingTimeInterval(5)
        copies.forEach { $0.terminate() }
        while !copies.allSatisfy(\.isTerminated) {
            guard Date() < end else {
                throw UpdateError("Another copy is still running. Quit it first.")
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }

    /// If the copy runs already, it only shows its window.
    private func open(_ installed: URL) throws {
        guard otherCopies.contains(where: { $0.bundleURL?.standardizedFileURL == installed.standardizedFileURL }) else {
            try start(installed)
            return
        }
        NSWorkspace.shared.openApplication(at: installed, configuration: .init()) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    private func start(_ installed: URL, updatedFrom old: String? = nil) throws {
        let update = old.map { [UpdateController.restartArgument, $0] } ?? []
        try Successor.open(installed, arguments: [Relocation.argument] + update)
        NSApp.terminate(nil)
    }
}
