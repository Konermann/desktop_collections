import AppKit
import Carbon
import Foundation

enum AppleEventURLDeliveryResult: Equatable {
    case delivered
    case processTerminated
    case timedOut
    case failed(String)

    var succeeded: Bool {
        self == .delivered
    }
}

final class AppleEventURLDeliveryService {
    private let deliveryQueue = DispatchQueue(
        label: "io.github.konermann.desktopcollections.apple-event-delivery",
        qos: .userInitiated,
        attributes: .concurrent
    )

    func awaitApplicationLaunchReady(
        _ application: NSRunningApplication,
        timeout: TimeInterval = LinkDeliveryPipelinePolicy.launchReadinessTimeout,
        completion: @escaping (_ isReady: Bool, _ isTerminated: Bool) -> Void
    ) {
        if application.isTerminated {
            completion(false, true)
            return
        }
        if application.isFinishedLaunching {
            completion(true, false)
            return
        }

        let targetPID = application.processIdentifier
        let startTime = Date()
        var finished = false
        var launchObservation: NSKeyValueObservation?
        var terminateObservation: NSKeyValueObservation?
        var workspaceLaunchObserver: NSObjectProtocol?
        var workspaceTerminateObserver: NSObjectProtocol?
        var timeoutWorkItem: DispatchWorkItem?
        var pollWorkItem: DispatchWorkItem?

        func finish(isReady: Bool, isTerminated: Bool) {
            guard !finished else {
                return
            }
            finished = true
            launchObservation?.invalidate()
            launchObservation = nil
            terminateObservation?.invalidate()
            terminateObservation = nil
            if let workspaceLaunchObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(workspaceLaunchObserver)
            }
            if let workspaceTerminateObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(workspaceTerminateObserver)
            }
            timeoutWorkItem?.cancel()
            pollWorkItem?.cancel()
            completion(isReady, isTerminated)
        }

        func evaluate() {
            if application.isTerminated {
                finish(isReady: false, isTerminated: true)
            } else if application.isFinishedLaunching {
                finish(isReady: true, isTerminated: false)
            }
        }

        launchObservation = application.observe(\.isFinishedLaunching, options: [.new]) { _, _ in
            DispatchQueue.main.async { evaluate() }
        }
        terminateObservation = application.observe(\.isTerminated, options: [.new]) { _, _ in
            DispatchQueue.main.async { evaluate() }
        }
        workspaceLaunchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            let launched = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if launched?.processIdentifier == targetPID {
                evaluate()
            }
        }
        workspaceTerminateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            let terminated = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if terminated?.processIdentifier == targetPID {
                finish(isReady: false, isTerminated: true)
            }
        }

        func schedulePoll() {
            guard !finished else {
                return
            }
            let elapsed = Date().timeIntervalSince(startTime)
            let interval = LinkDeliveryPipelinePolicy.pollInterval(elapsed: elapsed)
            let work = DispatchWorkItem {
                evaluate()
                schedulePoll()
            }
            pollWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: work)
        }

        let timeoutWork = DispatchWorkItem {
            evaluate()
            finish(isReady: application.isFinishedLaunching, isTerminated: application.isTerminated)
        }
        timeoutWorkItem = timeoutWork
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: timeoutWork)

        evaluate()
        schedulePoll()
    }

    func deliverURLs(
        _ urls: [URL],
        to application: NSRunningApplication,
        appName: String,
        launchURL: URL?,
        allowWorkspaceFallback: Bool,
        timeout: TimeInterval = LinkDeliveryPipelinePolicy.appleEventDeliveryBudget,
        completion: @escaping (AppleEventURLDeliveryResult) -> Void
    ) {
        guard !urls.isEmpty else {
            completion(.delivered)
            return
        }
        if application.isTerminated {
            completion(.processTerminated)
            return
        }

        let startTime = Date()
        awaitApplicationLaunchReady(application) { [weak self, application] isReady, isTerminated in
            guard let self else {
                completion(.failed("Delivery service deallocated."))
                return
            }
            if isTerminated || application.isTerminated {
                completion(.processTerminated)
                return
            }
            if !isReady {
                desktopCollectionsDebugLog(
                    "application did not finish launching before URL delivery app=\(appName) pid=\(application.processIdentifier)",
                    category: "Links"
                )
            }
            let deadline = Date().addingTimeInterval(timeout)
            self.deliverURLIndex(
                0,
                in: urls,
                to: application,
                appName: appName,
                launchURL: launchURL,
                allowWorkspaceFallback: allowWorkspaceFallback,
                attempt: 0,
                startTime: startTime,
                deadline: deadline,
                completion: completion
            )
        }
    }

    private func deliverURLIndex(
        _ index: Int,
        in urls: [URL],
        to application: NSRunningApplication,
        appName: String,
        launchURL: URL?,
        allowWorkspaceFallback: Bool,
        attempt: Int,
        startTime: Date,
        deadline: Date,
        completion: @escaping (AppleEventURLDeliveryResult) -> Void
    ) {
        guard index < urls.count else {
            let elapsedMs = Int(Date().timeIntervalSince(startTime) * 1000)
            desktopCollectionsDebugLog(
                "verified AppleEvent URL delivery app=\(appName) pid=\(application.processIdentifier) count=\(urls.count) attempts=\(attempt + 1) elapsedMs=\(elapsedMs)",
                category: "Links"
            )
            completion(.delivered)
            return
        }

        if application.isTerminated {
            completion(.processTerminated)
            return
        }

        let url = urls[index]
        let pid = application.processIdentifier
        let remaining = max(0.3, deadline.timeIntervalSinceNow)
        let perAttemptTimeout = min(LinkDeliveryPipelinePolicy.appleEventPerAttemptTimeout, remaining)

        deliveryQueue.async { [weak self, application] in
            let outcome = Self.sendGetURLEvent(
                url: url,
                processID: pid,
                timeout: perAttemptTimeout
            )
            DispatchQueue.main.async {
                guard let self else {
                    completion(.failed("Delivery service deallocated."))
                    return
                }
                let decision = LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
                    transportStatus: outcome.transportStatus,
                    replyErrorNumber: outcome.replyErrorNumber,
                    isTerminated: application.isTerminated,
                    isFinishedLaunching: application.isFinishedLaunching
                )
                self.handleDecision(
                    decision,
                    urlIndex: index,
                    urls: urls,
                    application: application,
                    appName: appName,
                    launchURL: launchURL,
                    allowWorkspaceFallback: allowWorkspaceFallback,
                    attempt: attempt,
                    startTime: startTime,
                    deadline: deadline,
                    completion: completion
                )
            }
        }
    }

    private func handleDecision(
        _ decision: AppleEventDeliveryDecision,
        urlIndex: Int,
        urls: [URL],
        application: NSRunningApplication,
        appName: String,
        launchURL: URL?,
        allowWorkspaceFallback: Bool,
        attempt: Int,
        startTime: Date,
        deadline: Date,
        completion: @escaping (AppleEventURLDeliveryResult) -> Void
    ) {
        switch decision {
        case .delivered, .unanswered:
            // A busy app opens the link later. Sending it again, or to another app, would open it twice.
            if decision == .unanswered {
                desktopCollectionsDebugLog(
                    "URL delivered without a reply app=\(appName) pid=\(application.processIdentifier)",
                    category: "Links"
                )
            }
            deliverURLIndex(
                urlIndex + 1,
                in: urls,
                to: application,
                appName: appName,
                launchURL: launchURL,
                allowWorkspaceFallback: allowWorkspaceFallback,
                attempt: attempt,
                startTime: startTime,
                deadline: deadline,
                completion: completion
            )
        case .processTerminated:
            desktopCollectionsDebugLog(
                "target process terminated during URL delivery app=\(appName) pid=\(application.processIdentifier)",
                category: "Links"
            )
            completion(.processTerminated)
        case .retryNotReady:
            let delay = LinkDeliveryPipelinePolicy.appleEventRetryDelay(attempt: attempt)
            guard Date().addingTimeInterval(delay) < deadline else {
                desktopCollectionsDebugLog(
                    "URL delivery budget exhausted while waiting for app readiness app=\(appName) pid=\(application.processIdentifier) attempts=\(attempt + 1)",
                    category: "Links"
                )
                completion(.timedOut)
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, application] in
                self?.deliverURLIndex(
                    urlIndex,
                    in: urls,
                    to: application,
                    appName: appName,
                    launchURL: launchURL,
                    allowWorkspaceFallback: allowWorkspaceFallback,
                    attempt: attempt + 1,
                    startTime: startTime,
                    deadline: deadline,
                    completion: completion
                )
            }
        case .fallbackWorkspaceOpen:
            guard allowWorkspaceFallback, let launchURL else {
                desktopCollectionsDebugLog(
                    "AppleEvent Automation permission denied and workspace fallback unavailable app=\(appName)",
                    category: "Links"
                )
                completion(.failed("Automation permission denied for \(appName)."))
                return
            }
            let remainingURLs = Array(urls[urlIndex...])
            desktopCollectionsDebugLog(
                "AppleEvent Automation permission denied; falling back to LaunchServices open app=\(appName) count=\(remainingURLs.count)",
                category: "Links"
            )
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.createsNewApplicationInstance = false
            config.allowsRunningApplicationSubstitution = false
            NSWorkspace.shared.open(
                remainingURLs,
                withApplicationAt: launchURL,
                configuration: config
            ) { _, error in
                DispatchQueue.main.async {
                    if let error {
                        completion(.failed(error.localizedDescription))
                    } else {
                        completion(.delivered)
                    }
                }
            }
        case let .failed(status):
            desktopCollectionsDebugLog(
                "AppleEvent URL delivery failed app=\(appName) pid=\(application.processIdentifier) status=\(status)",
                category: "Links"
            )
            completion(.failed("AppleEvent error \(status)."))
        }
    }

    private struct RawAppleEventOutcome {
        var transportStatus: OSStatus
        var replyErrorNumber: OSStatus?
    }

    private static func sendGetURLEvent(
        url: URL,
        processID: pid_t,
        timeout: TimeInterval
    ) -> RawAppleEventOutcome {
        let targetDescriptor = NSAppleEventDescriptor(processIdentifier: processID)
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kInternetEventClass),
            eventID: AEEventID(kAEGetURL),
            targetDescriptor: targetDescriptor,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(
            NSAppleEventDescriptor(string: url.absoluteString),
            forKeyword: AEKeyword(keyDirectObject)
        )

        do {
            let reply = try event.sendEvent(
                options: [.waitForReply],
                timeout: timeout
            )
            let replyError = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value
            return RawAppleEventOutcome(
                transportStatus: 0,
                replyErrorNumber: replyError
            )
        } catch let error as NSError {
            return RawAppleEventOutcome(
                transportStatus: OSStatus(error.code),
                replyErrorNumber: nil
            )
        } catch {
            return RawAppleEventOutcome(
                transportStatus: OSStatus(errAEEventFailed),
                replyErrorNumber: nil
            )
        }
    }
}
