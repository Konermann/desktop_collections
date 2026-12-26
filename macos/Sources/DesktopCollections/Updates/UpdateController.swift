import AppKit

/// Keeps the app up to date if the user turned that on. Without it, only "Check Now" uses the network.
final class UpdateController: NSObject, NSMenuItemValidation {
    static let restartArgument = "--updated-from"

    private unowned let app: AppCoordinator
    private let installer = UpdateInstaller(bundle: Bundle.main.bundleURL)
    private let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    private var timer: Timer?
    private var isBusy = false
    private var availableUpdate: AvailableUpdate?
    /// Downloaded and checked. Gets installed as soon as nobody uses the computer.
    private var readyUpdate: (version: AppVersion, app: URL)?
    private var menuItem: NSMenuItem?
    private var automaticSwitch: NSSwitch?
    private var checkButton: NSButton?
    private var resultLabel: NSTextField?

    init(app: AppCoordinator) {
        self.app = app
    }

    private var isAutomatic: Bool {
        app.settings.automaticUpdatesEnabled == true
    }

    func start() {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: Self.restartArgument), arguments.indices.contains(index + 1) {
            app.setStatus("Updated Desktop Collections from \(arguments[index + 1]) to \(currentVersion).")
        }
        applySetting()
    }

    /// Checks two minutes after the start, when a login has settled, and then once a day.
    func applySetting() {
        automaticSwitch?.state = isAutomatic ? .on : .off
        guard isAutomatic else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else {
            return
        }
        let timer = Timer(
            fire: Date().addingTimeInterval(120),
            interval: 24 * 60 * 60,
            repeats: true
        ) { [weak self] _ in
            self?.updateAutomatically()
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func addSettings(to stack: NSStackView) {
        let automaticSwitch = settingsSwitch(target: self, action: #selector(toggleAutomaticUpdates(_:)))
        self.automaticSwitch = automaticSwitch
        stack.addArrangedSubview(switchRow(
            "Install Updates Automatically",
            switchControl: automaticSwitch,
            toolTip: "Off by default. Looks for a new version once a day, checks its signature, and restarts while you are away."
        ))

        let button = DesktopCollectionsButton(title: "Check Now", target: self, action: #selector(checkNow(_:)))
        button.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.bezelStyle = .rounded
        checkButton = button
        let label = copyableLabel("Version \(currentVersion)")
        label.textColor = .secondaryLabelColor
        resultLabel = label
        let row = horizontalRow()
        row.addArrangedSubview(button)
        row.addArrangedSubview(label)
        stack.addArrangedSubview(row)
        applySetting()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        !isBusy
    }

    @objc private func toggleAutomaticUpdates(_ sender: NSSwitch) {
        app.settings.automaticUpdatesEnabled = sender.state == .on ? true : nil
        app.saveSettings()
        applySetting()
        guard isAutomatic else {
            app.setStatus("Automatic updates are off.")
            return
        }
        if let obstacle = installer.obstacle {
            app.setStatus("New versions will be announced in the menu, but not installed. \(obstacle)")
        } else {
            app.setStatus("Automatic updates are on.")
        }
    }

    @objc private func checkNow(_ sender: Any?) {
        run(showing: "Checking...") { [self] in
            guard let update = try await newestUpdate() else {
                resultLabel?.stringValue = "Version \(currentVersion) is the newest."
                return
            }
            resultLabel?.stringValue = "Version \(update.version) is available."
            announce(update)
            // Not in here, because shortcuts and links would have to wait for the answer.
            perform(#selector(showAvailableUpdate(_:)), with: nil, afterDelay: 0)
        }
    }

    @objc private func showAvailableUpdate(_ sender: Any?) {
        guard let availableUpdate, askToInstall(availableUpdate) else {
            return
        }
        run(showing: "Version \(availableUpdate.version) is available.") { [self] in
            try await install(availableUpdate)
        }
    }

    private func updateAutomatically() {
        guard readyUpdate == nil else {
            return
        }
        run { [self] in
            guard let update = try await newestUpdate() else {
                return
            }
            announce(update)
            if installer.obstacle == nil {
                readyUpdate = (update.version, try await installer.prepare(update))
                installWhenQuiet()
            }
        }
    }

    private func installWhenQuiet() {
        guard let readyUpdate else {
            return
        }
        guard isAutomatic else {
            self.readyUpdate = nil
            try? FileManager.default.removeItem(at: readyUpdate.app.deletingLastPathComponent())
            return
        }
        guard !isBusy, isQuietMoment else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
                self?.installWhenQuiet()
            }
            return
        }
        run { [self] in
            try replaceAndRestart(with: readyUpdate.app)
        }
    }

    /// Nobody waits for the switcher or a link, reads a message or changes settings.
    private var isQuietMoment: Bool {
        guard app.switcherCoordinator.renderer.panel?.isVisible != true,
              app.window?.isVisible != true,
              !app.onboardingCoordinator.isVisible,
              !app.incomingURLCoordinator.holdsLinks,
              !app.linkAlertController.isWaitingForUser else {
            return false
        }
        let anyInput = CGEventType(rawValue: ~0)!
        return app.sessionLifecycleController.isSessionLocked ||
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) > 180
    }

    private func newestUpdate() async throws -> AvailableUpdate? {
        guard let version = AppVersion(currentVersion) else {
            throw UpdateError("Test versions are updated by hand.")
        }
        return try await installer.newestUpdate(after: version)
    }

    private func install(_ update: AvailableUpdate) async throws {
        if let readyUpdate, readyUpdate.version == update.version {
            try replaceAndRestart(with: readyUpdate.app)
        } else {
            try replaceAndRestart(with: await installer.prepare(update))
        }
    }

    private func replaceAndRestart(with newApp: URL) throws {
        readyUpdate = nil
        try installer.replaceApp(with: newApp)
        app.systemController.restart(arguments: [Self.restartArgument, currentVersion])
    }

    private func announce(_ update: AvailableUpdate) {
        availableUpdate = update
        let item = menuItem ?? NSMenuItem(title: "", action: #selector(showAvailableUpdate(_:)), keyEquivalent: "")
        item.title = "Update to \(update.version)..."
        if menuItem == nil {
            item.target = self
            app.statusItem.menu?.insertItem(item, at: 0)
            menuItem = item
        }
    }

    /// Shows the release page instead if this copy cannot replace itself.
    private func askToInstall(_ update: AvailableUpdate) -> Bool {
        let obstacle = installer.obstacle
        let alert = NSAlert()
        alert.messageText = "Desktop Collections \(update.version) is available"
        alert.informativeText = obstacle ?? "You have version \(currentVersion). The app checks the update, installs it and restarts."
        if obstacle == nil {
            alert.addButton(withTitle: "Install and Restart")
        }
        let pageButton = alert.addButton(withTitle: "Show Release")
        alert.addButton(withTitle: "Later").keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response.rawValue == pageButton.tag {
            NSWorkspace.shared.open(update.page)
        }
        return obstacle == nil && response == .alertFirstButtonReturn
    }

    /// Runs one check or installation at a time. A failed automatic check stays quiet and is repeated the next day.
    private func run(showing message: String? = nil, _ work: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else {
            return
        }
        isBusy = true
        checkButton?.isEnabled = false
        if let message {
            resultLabel?.stringValue = message
        }
        Task { @MainActor in
            do {
                try await work()
            } catch {
                desktopCollectionsDebugLog("update failed error=\(error.localizedDescription)", category: "Updates")
                if message != nil {
                    resultLabel?.stringValue = "Version \(currentVersion)"
                    app.setStatus("Update failed: \(error.localizedDescription)", isError: true)
                }
            }
            isBusy = false
            checkButton?.isEnabled = true
        }
    }
}
