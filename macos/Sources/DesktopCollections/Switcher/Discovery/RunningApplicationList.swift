import AppKit

/// The running apps that belong into the switcher: all with a Dock icon, and those menu bar apps that the user
/// has put into a collection. macOS reports which apps start and quit and whose Dock icon comes or goes, so
/// nobody has to ask every process again and again.
final class RunningApplicationList {
    private final class Entry {
        let application: NSRunningApplication
        var isInMenuBar: Bool
        private let dockIconObservation: NSKeyValueObservation

        init(_ application: NSRunningApplication, dockIconChanged: @escaping (NSRunningApplication) -> Void) {
            self.application = application
            isInMenuBar = application.isInMenuBar
            dockIconObservation = application.observe(\.activationPolicy) { application, _ in
                DispatchQueue.main.async { dockIconChanged(application) }
            }
        }

        deinit {
            // Before the app itself goes away. Otherwise AppKit still tells it about changes later and crashes.
            dockIconObservation.invalidate()
        }
    }

    /// Everything that runs. Tests and tools replace it, so that they never see the real apps.
    var runningApplications: () -> [NSRunningApplication] = { NSWorkspace.shared.runningApplications } {
        didSet {
            // What macOS reports is about the real apps.
            stopListening()
        }
    }
    /// Where the apps are that count without a Dock icon.
    var menuBarApplicationPaths: () -> Set<String> = { [] }
    private let queue = DispatchQueue(
        label: "io.github.konermann.desktopcollections.running-applications",
        qos: .utility
    )
    private var entries: [Entry]?
    private var lastCheck: TimeInterval = 0
    private var workspaceObservation: NSKeyValueObservation?
    private var activationObserver: NSObjectProtocol?

    init() {
        workspaceObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.old, .new]) { [weak self] _, change in
            guard change.kind == .insertion || change.kind == .removal else {
                return
            }
            let started = change.newValue ?? []
            let ended = change.oldValue ?? []
            DispatchQueue.main.async {
                self?.remove(ended)
                started.forEach { self?.add($0) }
            }
        }
        // Some programs only get a Dock icon after they have started, for example a Chrome that ran without a window
        // for its web apps. The icon can also come a moment later than the window.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] in
            if let application = $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.add(application)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.add(application) }
            }
        }
    }

    deinit {
        stopListening()
    }

    private func stopListening() {
        workspaceObservation = nil
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        activationObserver = nil
    }

    func current() -> [NSRunningApplication] {
        guard let entries else {
            refresh()
            return entries?.map(\.application) ?? []
        }
        guard entries.contains(where: \.isInMenuBar) else {
            return entries.map(\.application)
        }
        let menuBarPaths = menuBarApplicationPaths()
        return entries.filter { !$0.isInMenuBar || $0.application.isAt(menuBarPaths) }.map(\.application)
    }

    /// Checks every process now. Returns whether there are apps that were not in the list.
    @discardableResult
    func refresh() -> Bool {
        let known = Set((entries ?? []).map(\.application))
        replace(with: runningApplications().filter(belongsInSwitcher()))
        return entries?.contains { !known.contains($0.application) } == true
    }

    /// Finds what macOS did not report. Checking every process takes a while, so this happens at most once a minute.
    func checkInBackground() {
        let now = ProcessInfo.processInfo.systemUptime
        guard entries != nil, now - lastCheck > 60 else {
            return
        }
        lastCheck = now
        queue.async { [weak self, runningApplications, belongsInSwitcher = belongsInSwitcher()] in
            let found = runningApplications().filter(belongsInSwitcher)
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                let known = (self.entries ?? []).map(\.application)
                self.remove(Set(known).subtracting(found).filter(\.isTerminated))
                found.forEach(self.add)
            }
        }
    }

    private func replace(with applications: [NSRunningApplication]) {
        let known = Dictionary((entries ?? []).map { ($0.application, $0) }) { first, _ in first }
        entries = applications.map { application in
            let entry = known[application] ?? makeEntry(application)
            entry.isInMenuBar = application.isInMenuBar
            return entry
        }
    }

    private func add(_ application: NSRunningApplication) {
        guard let entries, !entries.contains(where: { $0.application == application }),
              belongsInSwitcher()(application) else {
            return
        }
        self.entries = entries + [makeEntry(application)]
    }

    func remove(_ applications: some Collection<NSRunningApplication>) {
        entries?.removeAll { applications.contains($0.application) }
    }

    private func makeEntry(_ application: NSRunningApplication) -> Entry {
        Entry(application) { [weak self] in self?.dockIconChanged(of: $0) }
    }

    private func dockIconChanged(of application: NSRunningApplication) {
        guard let index = entries?.firstIndex(where: { $0.application == application }) else {
            return
        }
        if belongsInSwitcher()(application) {
            entries?[index].isInMenuBar = application.isInMenuBar
        } else {
            entries?.remove(at: index)
        }
    }

    private func belongsInSwitcher() -> (NSRunningApplication) -> Bool {
        let menuBarPaths = menuBarApplicationPaths()
        return { application in
            guard !application.isTerminated,
                  application.facts.processID != ProcessInfo.processInfo.processIdentifier else {
                return false
            }
            if application.activationPolicy == .regular {
                // Now and then, macOS lists a browser that a tool runs without a window like any other app.
                return ProcessArguments(processID: application.facts.processID)?.isHeadless != true
            }
            return application.isInMenuBar && application.isAt(menuBarPaths)
        }
    }
}

extension NSRunningApplication {
    /// Whether it runs without a Dock icon but can have windows.
    var isInMenuBar: Bool {
        activationPolicy == .accessory
    }

    /// What macOS knows about it now. An object can miss a change, for example the end of the start, and then keeps
    /// telling the old state.
    var upToDate: NSRunningApplication {
        NSRunningApplication(processIdentifier: processIdentifier) ?? self
    }

    fileprivate func isAt(_ paths: Set<String>) -> Bool {
        facts.bundlePath.map(paths.contains) == true
    }
}
