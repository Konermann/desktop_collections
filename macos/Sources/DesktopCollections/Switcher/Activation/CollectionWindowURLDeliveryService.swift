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
        targetWindowIDs: Set<WindowID>? = nil,
        closeInitialBlankTabAfterDelivery: Bool = false,
        completion: @escaping (LinkDeliveryResult) -> Void
    ) {
        if application.isTerminated {
            completion(.processTerminated)
            return
        }

        if let targetWindowIDs, !targetWindowIDs.isEmpty {
            ensureWindowFocusedAndReady(
                for: application,
                targetWindowIDs: targetWindowIDs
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
                    cleanupSession: cleanupSession,
                    completion: completion
                )
            }
            return
        }

        if application.isHidden {
            _ = application.unhide()
        }
        _ = application.activate(options: [])
        deliverAfterWindowReady(
            urls,
            to: application,
            appName: appName,
            cleanupSession: nil,
            completion: completion
        )
    }

    private func deliverAfterWindowReady(
        _ urls: [URL],
        to application: NSRunningApplication,
        appName: String,
        cleanupSession: BrowserInitialTabCleanupService.CleanupSession?,
        completion: @escaping (LinkDeliveryResult) -> Void
    ) {
        guard !urls.isEmpty else {
            completion(application.isTerminated ? .processTerminated : .delivered)
            return
        }
        appleEventURLDelivery.deliverURLs(urls, to: application, appName: appName) { [weak self, application] result in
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
        completion: @escaping () -> Void
    ) {
        if application.isHidden {
            _ = application.unhide()
        }
        _ = windowFocusService.focusWindow(
            processID: application.processIdentifier,
            matching: targetWindowIDs
        )
        _ = application.activate(options: [])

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
