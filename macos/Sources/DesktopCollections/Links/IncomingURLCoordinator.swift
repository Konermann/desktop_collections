import Foundation

final class IncomingURLCoordinator {
    private unowned let app: AppCoordinator
    private var pendingURLs: [URL] = []
    private var isPrepared = false
    private var isProcessing = false

    init(app: AppCoordinator) {
        self.app = app
    }

    func prepareForRuntime() {
        guard !isPrepared else {
            return
        }
        app.linkRoutingController.prepareForRuntime()
        app.codeLinkRoutingController.prepareForRuntime()
        isPrepared = true
        processNext()
    }

    func handle(_ urls: [URL]) {
        pendingURLs.append(contentsOf: urls)
        processNext()
    }

    func resumePendingAfterUnlock() {
        processNext()
    }

    private func processNext() {
        guard isPrepared,
              !isProcessing,
              !app.sessionLifecycleController.isSessionLocked,
              !pendingURLs.isEmpty else {
            return
        }
        isProcessing = true
        let url = pendingURLs.removeFirst()
        switch url.scheme?.lowercased() {
        case "http", "https":
            app.linkRoutingController.handle([url]) { [weak self] in
                self?.finishCurrent()
            }
        case "vscode", "vscodium", "cursor":
            app.codeLinkRoutingController.handle(url) { [weak self] in
                self?.finishCurrent()
            }
        case IncomingLinkPolicy.desktopCollectionsScheme:
            app.applicationLinkRoutingController.handle(url) { [weak self] in
                self?.finishCurrent()
            }
        default:
            desktopCollectionsDebugLog("ignored unsupported incoming URL scheme", category: "Links")
            finishCurrent()
        }
    }

    private func finishCurrent() {
        isProcessing = false
        processNext()
    }
}
