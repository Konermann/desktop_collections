import AppKit
import Carbon
import Foundation

enum LinkDeliveryResult: Equatable {
    case delivered
    case processTerminated
    case timedOut
    case failed(String)

    var succeeded: Bool {
        self == .delivered
    }

    /// For the user.
    var problem: String {
        switch self {
        case .delivered: ""
        case .processTerminated: "It quit in the meantime."
        case .timedOut: "It did not respond."
        case let .failed(reason): reason
        }
    }
}

extension NSRunningApplication {
    /// Whether macOS can tell this process by the path of its app. A copy made with Parall runs the app of
    /// the original, so if both are open, only the process ID leads to the right one.
    var isOnlyCopy: Bool {
        guard let bundleIdentifier, let bundlePath = bundleURL?.standardizedFileURL.path else {
            return false
        }
        // Not runningApplications(withBundleIdentifier:), which now and then finds nothing while other
        // apps start or quit.
        return !NSWorkspace.shared.runningApplications.contains {
            $0.processIdentifier != processIdentifier && $0.bundleIdentifier == bundleIdentifier &&
                $0.bundleURL?.standardizedFileURL.path == bundlePath
        }
    }
}

extension NSAppleEventDescriptor.SendOptions {
    /// An error comes back instead of a question to the user, which would hold up the app.
    static let neverAsk = NSAppleEventDescriptor.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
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
        if application.upToDate.isFinishedLaunching {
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
            } else if application.upToDate.isFinishedLaunching {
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
            finish(isReady: application.upToDate.isFinishedLaunching, isTerminated: application.isTerminated)
        }
        timeoutWorkItem = timeoutWork
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: timeoutWork)

        evaluate()
        schedulePoll()
    }

    /// Hands links and files to an app that is running or about to run.
    func deliverURLs(
        _ urls: [URL],
        to application: NSRunningApplication,
        appName: String,
        completion: @escaping (LinkDeliveryResult) -> Void
    ) {
        guard !urls.isEmpty else {
            completion(.delivered)
            return
        }
        let delivery = Delivery(urls: urls, application: application, appName: appName, completion: completion)
        // macOS keeps a link for an app that starts slowly, but only if it can tell which one is meant.
        let mustBeReady = !application.upToDate.isFinishedLaunching && !application.isOnlyCopy
        awaitApplicationLaunchReady(
            application,
            timeout: mustBeReady
                ? LinkDeliveryPipelinePolicy.longestLaunch
                : LinkDeliveryPipelinePolicy.launchReadinessTimeout
        ) { [self] isReady, isTerminated in
            guard !isTerminated else {
                completion(.processTerminated)
                return
            }
            if !isReady {
                delivery.log("application did not finish launching before URL delivery")
                guard !mustBeReady else {
                    completion(.timedOut)
                    return
                }
            }
            // macOS finds a process by its app. Of several, only an event reaches the right one.
            if application.isOnlyCopy {
                openWithWorkspace(delivery, from: 0)
            } else {
                sendInTime(delivery, from: 0)
            }
        }
    }

    private func sendInTime(_ delivery: Delivery, from index: Int) {
        send(
            delivery,
            from: index,
            deadline: Date().addingTimeInterval(LinkDeliveryPipelinePolicy.appleEventDeliveryBudget)
        )
    }

    private func send(_ delivery: Delivery, from index: Int, attempt: Int = 0, deadline: Date) {
        guard index < delivery.urls.count else {
            delivery.log("verified AppleEvent URL delivery count=\(index) elapsedMs=\(delivery.elapsedMs)")
            delivery.completion(.delivered)
            return
        }
        let application = delivery.application
        let url = delivery.urls[index]
        let processID = application.processIdentifier
        let timeout = min(
            url.isFileURL
                ? LinkDeliveryPipelinePolicy.fileConfirmationTimeout
                : LinkDeliveryPipelinePolicy.appleEventPerAttemptTimeout,
            max(0.3, deadline.timeIntervalSinceNow)
        )
        deliveryQueue.async { [self] in
            let outcome = Self.sendOpenEvent(url: url, processID: processID, timeout: timeout)
            DispatchQueue.main.async { [self] in
                let decision = LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
                    transportStatus: outcome.transportStatus,
                    replyErrorNumber: outcome.replyErrorNumber,
                    isTerminated: application.isTerminated,
                    isFinishedLaunching: application.upToDate.isFinishedLaunching
                )
                switch decision {
                case .delivered:
                    send(delivery, from: index + 1, deadline: deadline)
                case .unanswered:
                    // A busy app opens the link later. Sending it again, or to another app, would open it twice.
                    delivery.log("URL delivered without a reply")
                    send(delivery, from: index + 1, deadline: deadline)
                case .processTerminated:
                    delivery.log("target process terminated during URL delivery")
                    delivery.completion(.processTerminated)
                case .retryNotReady:
                    let delay = LinkDeliveryPipelinePolicy.appleEventRetryDelay(attempt: attempt)
                    guard Date().addingTimeInterval(delay) < deadline else {
                        delivery.log("app did not get ready attempts=\(attempt + 1)")
                        openWithWorkspace(delivery, from: index, otherwise: .timedOut)
                        return
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
                        send(delivery, from: index, attempt: attempt + 1, deadline: deadline)
                    }
                case .notPermitted where !delivery.hasAskedUser:
                    askForPermission(delivery, from: index)
                case .notPermitted:
                    openWithWorkspace(
                        delivery,
                        from: index,
                        otherwise: .failed(Self.missingPermission(for: delivery.appName))
                    )
                case let .failed(status):
                    delivery.log("AppleEvent URL delivery failed status=\(status)")
                    openWithWorkspace(delivery, from: index, otherwise: .failed("macOS reported error \(status)."))
                }
            }
        }
    }

    /// So far, macOS lets every app hand over links and files. Should it ever refuse, only the user can allow it.
    private func askForPermission(_ delivery: Delivery, from index: Int) {
        var delivery = delivery
        delivery.hasAskedUser = true
        let target = NSAppleEventDescriptor(processIdentifier: delivery.application.processIdentifier)
        deliveryQueue.async { [self, delivery] in
            // Returns when the user has answered, or at once if that was before.
            _ = target.aeDesc.map {
                AEDeterminePermissionToAutomateTarget($0, AEEventClass(typeWildCard), AEEventID(typeWildCard), true)
            }
            DispatchQueue.main.async { [self] in
                sendInTime(delivery, from: index)
            }
        }
    }

    /// The way every other app opens links. macOS finds the process by its app.
    private func openWithWorkspace(
        _ delivery: Delivery,
        from index: Int,
        otherwise failure: LinkDeliveryResult = .timedOut
    ) {
        guard delivery.application.isOnlyCopy, let bundleURL = delivery.application.bundleURL else {
            delivery.completion(failure)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.allowsRunningApplicationSubstitution = false
        NSWorkspace.shared.open(
            Array(delivery.urls[index...]),
            withApplicationAt: bundleURL,
            configuration: configuration
        ) { _, error in
            DispatchQueue.main.async {
                delivery.log(
                    "opened links through LaunchServices succeeded=\(error == nil) elapsedMs=\(delivery.elapsedMs)"
                )
                guard let error else {
                    delivery.completion(.delivered)
                    return
                }
                delivery.completion(
                    delivery.application.isTerminated ? .processTerminated : .failed(error.localizedDescription)
                )
            }
        }
    }

    private struct Delivery {
        var urls: [URL]
        var application: NSRunningApplication
        var appName: String
        var startTime = Date()
        var hasAskedUser = false
        var completion: (LinkDeliveryResult) -> Void

        var elapsedMs: Int {
            Int(Date().timeIntervalSince(startTime) * 1000)
        }

        func log(_ message: String) {
            desktopCollectionsDebugLog(
                "\(message) app=\(appName) pid=\(application.processIdentifier)",
                category: "Links"
            )
        }
    }

    private static func missingPermission(for appName: String) -> String {
        "Allow Desktop Collections to control \(appName) in System Settings > Privacy & Security > Automation."
    }

    private struct RawAppleEventOutcome {
        var transportStatus: OSStatus
        var replyErrorNumber: OSStatus?
    }

    /// Opens a file as a document, as Finder does, so that an app without access to the disk may read it.
    private static func sendOpenEvent(
        url: URL,
        processID: pid_t,
        timeout: TimeInterval
    ) -> RawAppleEventOutcome {
        let event = NSAppleEventDescriptor(
            eventClass: url.isFileURL ? AEEventClass(kCoreEventClass) : AEEventClass(kInternetEventClass),
            eventID: url.isFileURL ? AEEventID(kAEOpenDocuments) : AEEventID(kAEGetURL),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: processID),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        let content: NSAppleEventDescriptor
        if url.isFileURL {
            content = .list()
            content.insert(NSAppleEventDescriptor(fileURL: url), at: 1)
        } else {
            content = NSAppleEventDescriptor(string: url.absoluteString)
        }
        event.setParam(content, forKeyword: AEKeyword(keyDirectObject))

        do {
            let reply = try event.sendEvent(
                options: [.waitForReply, .neverAsk],
                timeout: timeout
            )
            let replyError = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value
            return RawAppleEventOutcome(
                transportStatus: 0,
                replyErrorNumber: replyError
            )
        } catch {
            return RawAppleEventOutcome(
                transportStatus: OSStatus((error as NSError).code),
                replyErrorNumber: nil
            )
        }
    }
}
