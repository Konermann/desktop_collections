import AppKit

/// Starts apps that are not open yet.
final class ApplicationStarter {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    /// Makes macOS start exactly the app at this place.
    func configuration(for applicationURL: URL) -> NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        // Another installation of the same app must not take its place.
        configuration.allowsRunningApplicationSubstitution = false
        // Only if it has to be: an app that runs without a Dock icon would start again and again.
        configuration.createsNewApplicationInstance = app.routedApplicationResolver.hasRunningCopy(of: applicationURL)
        return configuration
    }

    func start(_ applicationURL: URL, completion: @escaping (NSRunningApplication?, Error?) -> Void) {
        let request = app.switcherCoordinator.transitionController.generation
        // The app of a copy made with Parall never has a window. It only starts the original.
        let isParallCopy = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
            .contains { $0.bundlePath == applicationURL.standardizedFileURL.path }
        let configuration = configuration(for: applicationURL)
        if configuration.createsNewApplicationInstance, !isParallCopy,
           let running = app.routedApplicationResolver.process(of: applicationURL) {
            // It runs without a window, and macOS could show one of its copies.
            _ = app.switcherCoordinator.activationService.reopenApplication(running)
            activateOnceItHasAWindow(running)
            completion(running, nil)
            return
        }
        NSWorkspace.shared.openApplication(at: applicationURL, configuration: configuration) { [weak self] application, error in
            DispatchQueue.main.async {
                if let application, !isParallCopy {
                    self?.showWindowIfHidden(of: application, request: request)
                }
                completion(application, error)
            }
        }
    }

    /// An app without a Dock icon cannot come to the front. It gets one with its first window.
    func activateOnceItHasAWindow(_ application: NSRunningApplication) {
        let transitions = app.switcherCoordinator.transitionController
        let request = transitions.generation
        let deadline = Date().addingTimeInterval(5)
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
            guard transitions.generation == request, !application.isTerminated, Date() < deadline else {
                timer.invalidate()
                return
            }
            if application.upToDate.activationPolicy == .regular {
                timer.invalidate()
                application.activate(options: [])
            }
        }
    }

    /// Some apps start hidden in the menu bar, for example password managers. Whoever chose the app wants to see
    /// it, so it is asked for its window like with a second click on its icon.
    /// - Parameter request: The switch that this belongs to. After the next one, nothing may pop up any more.
    func showWindowIfHidden(of application: NSRunningApplication, request: Int) {
        let switcher = app.switcherCoordinator
        var start = HiddenApplicationStart()
        Timer.scheduledTimer(withTimeInterval: HiddenApplicationStart.checkInterval, repeats: true) { timer in
            guard switcher.transitionController.generation == request, !application.isTerminated else {
                timer.invalidate()
                return
            }
            let state = application.upToDate
            let step = start.next(
                hasDockIcon: state.activationPolicy == .regular,
                isReady: state.isFinishedLaunching,
                hasWindow: switcher.activationService.applicationHasVisibleNormalWindow(application)
            )
            guard step != .wait else {
                return
            }
            timer.invalidate()
            if step == .askForWindow {
                desktopCollectionsDebugLog(
                    "asking for the window of an app that started hidden pid=\(application.processIdentifier)",
                    category: "Switcher"
                )
                _ = switcher.activationService.reopenApplication(application)
            }
        }
    }
}

/// Finds out whether an app stays without a window after its start.
struct HiddenApplicationStart {
    enum Step {
        case wait
        case askForWindow
        case leaveAlone
    }

    static let checkInterval: TimeInterval = 0.25
    private var checks = 0
    private var checksWithWindow = 0
    private var checksWithoutWindow = 0

    /// Such an app can show its window for a moment and has a Dock icon at first, so one look is not enough.
    mutating func next(hasDockIcon: Bool, isReady: Bool, hasWindow: Bool) -> Step {
        checks += 1
        checksWithWindow = hasWindow ? checksWithWindow + 1 : 0
        checksWithoutWindow = !hasWindow && !hasDockIcon && isReady ? checksWithoutWindow + 1 : 0
        if checksWithoutWindow == 2 {
            return .askForWindow
        }
        return checksWithWindow == 4 || checks == 60 ? .leaveAlone : .wait
    }
}
