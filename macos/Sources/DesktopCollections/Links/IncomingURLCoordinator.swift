import Foundation

/// Takes every link that macOS sends and opens one after the other, so that they arrive in order.
final class IncomingURLCoordinator {
    private enum State {
        /// The settings are not loaded yet.
        case starting
        /// The welcome window is open. Web links work already, the others wait for its answers.
        case welcoming
        case ready
    }

    private struct WaitingLink {
        let url: URL
        /// The collection that was visible when the link arrived. A link before it may lead to another desktop.
        var collectionID: UUID?
    }

    /// Longer than a slow browser needs to start.
    private static let longestWait: TimeInterval = 20

    private unowned let app: AppCoordinator
    private var state = State.starting
    private var waitingLinks: [WaitingLink] = []
    private var watchdog: DispatchWorkItem?

    init(app: AppCoordinator) {
        self.app = app
    }

    /// Whether a link waits or is on its way.
    var holdsLinks: Bool {
        !waitingLinks.isEmpty || watchdog != nil
    }

    func prepareForWelcomeWindow() {
        state = .welcoming
        processNext()
    }

    func prepareForRuntime() {
        guard state != .ready else {
            return
        }
        app.linkRoutingController.prepareForRuntime()
        app.codeLinkRoutingController.prepareForRuntime()
        state = .ready
        // Links that have started the app came before the settings were loaded.
        let collectionID = app.linkCollectionResolver.visibleCollection()?.id
        for index in waitingLinks.indices where waitingLinks[index].collectionID == nil {
            waitingLinks[index].collectionID = collectionID
        }
        processNext()
    }

    func handle(_ urls: [URL]) {
        let collectionID = state == .starting ? nil : app.linkCollectionResolver.visibleCollection()?.id
        waitingLinks += urls.map { WaitingLink(url: $0, collectionID: collectionID) }
        processNext()
    }

    func resumePendingAfterUnlock() {
        processNext()
    }

    private func processNext() {
        guard !app.sessionLifecycleController.confirmSessionIsLocked(),
              watchdog == nil,
              let index = waitingLinks.firstIndex(where: canOpenNow) else {
            return
        }
        let link = waitingLinks.remove(at: index)
        let watchdog = DispatchWorkItem { [weak self] in
            desktopCollectionsDebugLog("a link takes too long, continuing with the next one", category: "Links")
            self?.watchdog = nil
            self?.processNext()
        }
        self.watchdog = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longestWait, execute: watchdog)

        open(link) { [weak self] in
            // After the watchdog, another link may be on its way.
            guard let self, self.watchdog === watchdog else {
                return
            }
            watchdog.cancel()
            self.watchdog = nil
            self.processNext()
        }
    }

    private func canOpenNow(_ link: WaitingLink) -> Bool {
        state == .ready || (state == .welcoming && IncomingLinkPolicy.kind(of: link.url) == .web)
    }

    private func open(_ link: WaitingLink, completion: @escaping () -> Void) {
        let url = link.url
        let configuration = app.settings.configurations.first { $0.id == link.collectionID }
            ?? app.linkCollectionResolver.visibleCollection()
        switch IncomingLinkPolicy.kind(of: url) {
        case .web where state == .welcoming:
            app.linkRoutingController.openWithPreviousBrowser(url, completion: completion)
        case .web:
            app.linkRoutingController.handle(url, in: configuration, completion: completion)
        case .editor:
            app.codeLinkRoutingController.handle(url, in: configuration, completion: completion)
        case .application:
            app.applicationLinkRoutingController.handle(url, in: configuration, completion: completion)
        case nil:
            app.linkAlertController.report(url, IncomingLinkError.unsupportedScheme)
            completion()
        }
    }
}
