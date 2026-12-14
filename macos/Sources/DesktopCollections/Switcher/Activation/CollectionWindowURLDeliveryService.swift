import AppKit
import Foundation

final class CollectionWindowURLDeliveryService {
    private let windowFocusService: ApplicationWindowFocusService
    private let appleEventURLDelivery: AppleEventURLDeliveryService
    private let initialTabCleanupService: BrowserInitialTabCleanupService

    init(
        windowFocusService: ApplicationWindowFocusService,
        appleEventURLDelivery: AppleEventURLDeliveryService,
        initialTabCleanupService: BrowserInitialTabCleanupService = BrowserInitialTabCleanupService()
    ) {
        self.windowFocusService = windowFocusService
        self.appleEventURLDelivery = appleEventURLDelivery
        self.initialTabCleanupService = initialTabCleanupService
    }

    func deliver(
        _ urls: [URL],
        to application: NSRunningApplication,
        appName: String,
        launchURL: URL?,
        targetWindowIDs: Set<WindowID>? = nil,
        activateApplication: Bool = true,
        allowWorkspaceFallback: Bool = true,
        closeInitialBlankTabAfterDelivery: Bool = false,
        completion: @escaping (AppleEventURLDeliveryResult) -> Void
    ) {
        if application.isTerminated {
            completion(.processTerminated)
            return
        }

        if let targetWindowIDs, !targetWindowIDs.isEmpty {
            ensureWindowFocusedAndReady(
                for: application,
                targetWindowIDs: targetWindowIDs,
                activateApplication: activateApplication
            ) { [weak self, application] in
                guard let self else {
                    completion(.failed("Window URL delivery service deallocated."))
                    return
                }
                let cleanupSession = (closeInitialBlankTabAfterDelivery && !urls.isEmpty)
                    ? self.initialTabCleanupService.beginCleanupSession(
                        processID: application.processIdentifier,
                        windowIDs: targetWindowIDs
                    )
                    : nil
                self.deliverAfterWindowReady(
                    urls,
                    to: application,
                    appName: appName,
                    launchURL: launchURL,
                    allowWorkspaceFallback: allowWorkspaceFallback,
                    cleanupSession: cleanupSession,
                    completion: completion
                )
            }
            return
        }

        if activateApplication {
            if application.isHidden {
                _ = application.unhide()
            }
            _ = application.activate(options: [])
        }
        deliverAfterWindowReady(
            urls,
            to: application,
            appName: appName,
            launchURL: launchURL,
            allowWorkspaceFallback: allowWorkspaceFallback,
            cleanupSession: nil,
            completion: completion
        )
    }

    private func deliverAfterWindowReady(
        _ urls: [URL],
        to application: NSRunningApplication,
        appName: String,
        launchURL: URL?,
        allowWorkspaceFallback: Bool,
        cleanupSession: BrowserInitialTabCleanupService.CleanupSession?,
        completion: @escaping (AppleEventURLDeliveryResult) -> Void
    ) {
        guard !urls.isEmpty else {
            completion(application.isTerminated ? .processTerminated : .delivered)
            return
        }
        appleEventURLDelivery.deliverURLs(
            urls,
            to: application,
            appName: appName,
            launchURL: launchURL,
            allowWorkspaceFallback: allowWorkspaceFallback
        ) { [weak self, application] result in
            guard let self,
                  let cleanupSession else {
                completion(result)
                return
            }
            guard result.succeeded else {
                self.initialTabCleanupService.closeInitialBlankTabIfNeeded(
                    for: application,
                    session: cleanupSession,
                    deliveredURLs: []
                ) {
                    completion(result)
                }
                return
            }
            self.initialTabCleanupService.closeInitialBlankTabIfNeeded(
                for: application,
                session: cleanupSession,
                deliveredURLs: urls
            ) {
                completion(result)
            }
        }
    }

    private func ensureWindowFocusedAndReady(
        for application: NSRunningApplication,
        targetWindowIDs: Set<WindowID>,
        activateApplication: Bool,
        completion: @escaping () -> Void
    ) {
        if application.isHidden {
            _ = application.unhide()
        }
        _ = windowFocusService.focusWindow(
            processID: application.processIdentifier,
            matching: targetWindowIDs
        )
        if activateApplication {
            _ = application.activate(options: [])
        }

        let deadline = Date().addingTimeInterval(
            LinkDeliveryPipelinePolicy.windowFocusReadinessTimeout
        )
        pollWindowFocus(
            for: application,
            targetWindowIDs: targetWindowIDs,
            deadline: deadline,
            attempt: 0,
            completion: completion
        )
    }

    private func pollWindowFocus(
        for application: NSRunningApplication,
        targetWindowIDs: Set<WindowID>,
        deadline: Date,
        attempt: Int,
        completion: @escaping () -> Void
    ) {
        if application.isTerminated {
            completion()
            return
        }
        let pid = application.processIdentifier
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        let isFocused = windowFocusService.isWindowFocused(
            processID: pid,
            matching: targetWindowIDs
        )
        if isFrontmost && isFocused {
            completion()
            return
        }
        if Date() >= deadline {
            desktopCollectionsDebugLog(
                "proceeding with URL delivery after window focus wait pid=\(pid) frontmost=\(isFrontmost) focused=\(isFocused)",
                category: "CollectionWindows"
            )
            completion()
            return
        }
        // Re-assert window focus once midway if macOS/app was still settling from a Space change.
        if attempt == 4 && !isFocused {
            _ = windowFocusService.focusWindow(processID: pid, matching: targetWindowIDs)
            _ = application.activate(options: [])
        }
        DispatchQueue.main.asyncAfter(
            deadline: .now() + LinkDeliveryPipelinePolicy.windowFocusPollInterval
        ) { [weak self, application] in
            self?.pollWindowFocus(
                for: application,
                targetWindowIDs: targetWindowIDs,
                deadline: deadline,
                attempt: attempt + 1,
                completion: completion
            )
        }
    }
}
