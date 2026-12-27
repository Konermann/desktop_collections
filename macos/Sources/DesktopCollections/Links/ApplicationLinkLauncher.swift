import AppKit
import Foundation

/// Starts an app and hands it the links and files that it should open.
final class ApplicationLinkLauncher {
    private unowned let app: AppCoordinator
    private let resolver: RoutedApplicationResolver

    init(app: AppCoordinator, resolver: RoutedApplicationResolver) {
        self.app = app
        self.resolver = resolver
    }

    /// - Parameter completion: Also gets the process, if there is one.
    func launch(
        _ target: RoutedApplicationResolution,
        opening urls: [URL],
        completion: @escaping (LinkDeliveryResult, NSRunningApplication?) -> Void
    ) {
        let configuration = app.switcherCoordinator.applicationStarter.configuration(for: target.launchURL)
        if configuration.createsNewApplicationInstance, !target.isParallShortcut,
           let running = resolver.process(of: target.launchURL) {
            // It runs without a window, and macOS could hand the links to one of its copies.
            app.switcherCoordinator.applicationStarter.activateOnceItHasAWindow(running)
            deliver(urls, to: running, of: target, completion: completion)
            return
        }
        let strategy = LinkDeliveryPipelinePolicy.launchStrategy(
            isParallShortcut: target.isParallShortcut,
            isBrowser: target.isBrowser
        )
        let completionHandler: (NSRunningApplication?, Error?) -> Void = { [weak self] application, error in
            DispatchQueue.main.async {
                self?.finish(
                    target,
                    opening: urls,
                    strategy: strategy,
                    startedApplication: application,
                    error: error,
                    completion: completion
                )
            }
        }

        switch strategy {
        case .openLinks:
            guard urls.isEmpty else {
                NSWorkspace.shared.open(
                    urls,
                    withApplicationAt: target.launchURL,
                    configuration: configuration,
                    completionHandler: completionHandler
                )
                return
            }
        case .arguments:
            configuration.arguments = urls.map(\.absoluteString)
        case .startThenDeliver:
            break
        }
        NSWorkspace.shared.openApplication(
            at: target.launchURL,
            configuration: configuration,
            completionHandler: completionHandler
        )
    }

    private func finish(
        _ target: RoutedApplicationResolution,
        opening urls: [URL],
        strategy: LinkLaunchStrategy,
        startedApplication: NSRunningApplication?,
        error: Error?,
        completion: @escaping (LinkDeliveryResult, NSRunningApplication?) -> Void
    ) {
        desktopCollectionsDebugLog(
            "started app name=\(target.reference.name) strategy=\(strategy) links=\(urls.count) succeeded=\(error == nil)",
            category: "Links"
        )
        if let error {
            // macOS also reports an error if an app takes long to start. Once it runs, it only needs its links.
            guard let running = resolver.runningApplication(for: target) ?? startedApplication,
                  !running.isTerminated else {
                completion(.failed(error.localizedDescription), nil)
                return
            }
            deliver(urls, to: running, of: target, completion: completion)
            return
        }
        guard target.isParallShortcut else {
            completion(.delivered, startedApplication)
            return
        }

        // macOS only knows about the small program that starts the copy.
        waitForProcess(
            of: target,
            startTime: Date()
        ) { [weak self] running in
            guard let self, let running else {
                completion(.failed("It did not start."), nil)
                return
            }
            self.deliver(strategy == .arguments ? [] : urls, to: running, of: target, completion: completion)
        }
    }

    private func deliver(
        _ urls: [URL],
        to application: NSRunningApplication,
        of target: RoutedApplicationResolution,
        completion: @escaping (LinkDeliveryResult, NSRunningApplication?) -> Void
    ) {
        app.appleEventURLDeliveryService.deliverURLs(
            urls,
            to: application,
            appName: target.reference.name
        ) { result in
            completion(result, application)
        }
    }

    private func waitForProcess(
        of target: RoutedApplicationResolution,
        startTime: Date,
        completion: @escaping (NSRunningApplication?) -> Void
    ) {
        let elapsed = Date().timeIntervalSince(startTime)
        if let running = resolver.runningApplication(for: target) {
            completion(running)
            return
        }
        guard elapsed < LinkDeliveryPipelinePolicy.copyStartTimeout else {
            completion(nil)
            return
        }
        DispatchQueue.main.asyncAfter(
            deadline: .now() + LinkDeliveryPipelinePolicy.pollInterval(elapsed: elapsed)
        ) { [weak self] in
            guard let self else {
                completion(nil)
                return
            }
            self.waitForProcess(of: target, startTime: startTime, completion: completion)
        }
    }
}
