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

    private func processNext() {
        guard isPrepared, !isProcessing, !pendingURLs.isEmpty else {
            return
        }
        isProcessing = true
        let url = pendingURLs.removeFirst()
        switch url.scheme?.lowercased() {
        case "http", "https":
            app.linkRoutingController.handle([url])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.finishCurrent()
            }
        case "vscode":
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
