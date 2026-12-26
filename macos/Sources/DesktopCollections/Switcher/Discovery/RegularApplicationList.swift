import AppKit

/// The running apps with a Dock icon. macOS needs more than 15 ms to check every process, so the
/// switcher keeps the list, adds apps when they start or come to the front, and checks it in the background.
final class RegularApplicationList {
    /// Everything that runs. Tests and tools replace it, so that they never see the real apps.
    var runningApplications: () -> [NSRunningApplication] = { NSWorkspace.shared.runningApplications }
    private let queue = DispatchQueue(
        label: "io.github.konermann.desktopcollections.regular-applications",
        qos: .utility
    )
    private var applications: [NSRunningApplication]?
    private var observers: [NSObjectProtocol] = []

    init() {
        let names = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didActivateApplicationNotification
        ]
        observers = names.map { name in
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] in
                if let application = $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    self?.add(application)
                }
            }
        }
    }

    deinit {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
    }

    func current() -> [NSRunningApplication] {
        let current = (applications ?? runningApplications()).filter(Self.belongsInSwitcher)
        applications = current
        return current
    }

    /// Checks every process now. Returns whether there are apps that were not in the list.
    @discardableResult
    func refresh() -> Bool {
        let known = Set(current())
        let found = runningApplications().filter(Self.belongsInSwitcher)
        applications = found
        return !known.isSuperset(of: found)
    }

    /// Finds apps that got a Dock icon without starting or coming to the front.
    func checkInBackground() {
        queue.async { [weak self, runningApplications] in
            let found = runningApplications().filter(Self.belongsInSwitcher)
            DispatchQueue.main.async {
                found.forEach { self?.add($0) }
            }
        }
    }

    private func add(_ application: NSRunningApplication) {
        guard let applications, !applications.contains(application), Self.belongsInSwitcher(application) else {
            return
        }
        self.applications = applications + [application]
    }

    private static func belongsInSwitcher(_ application: NSRunningApplication) -> Bool {
        application.activationPolicy == .regular &&
            !application.isTerminated &&
            application.processIdentifier != ProcessInfo.processInfo.processIdentifier
    }
}
