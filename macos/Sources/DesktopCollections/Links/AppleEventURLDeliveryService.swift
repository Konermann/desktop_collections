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
        let mustBeReady = !application.isFinishedLaunching && !application.isOnlyCopy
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
            chooseTransport(for: delivery)
        }
    }

    private func chooseTransport(for delivery: Delivery) {
        let processID = delivery.application.processIdentifier
        let canUseWorkspace = delivery.application.isOnlyCopy
        deliveryQueue.async { [self] in
            var transport = LinkDeliveryPipelinePolicy.transport(
                permission: Self.automationPermission(for: processID, asksUser: false),
                canUseWorkspace: canUseWorkspace
            )
            if transport == .askForPermission {
                // Returns when the user has answered.
                transport = LinkDeliveryPipelinePolicy.transport(
                    permission: Self.automationPermission(for: processID, asksUser: true),
                    canUseWorkspace: canUseWorkspace
                )
            }
            DispatchQueue.main.async { [self] in
                switch transport {
                case .appleEvent:
                    send(
                        delivery,
                        from: 0,
                        deadline: Date().addingTimeInterval(LinkDeliveryPipelinePolicy.appleEventDeliveryBudget)
                    )
                case .workspace:
                    openWithWorkspace(delivery, from: 0)
                case .askForPermission, .unavailable:
                    delivery.completion(
                        delivery.application.isTerminated
                            ? .processTerminated
                            : .failed(Self.missingPermission(for: delivery.appName))
                    )
                }
            }
        }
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
            LinkDeliveryPipelinePolicy.appleEventPerAttemptTimeout,
            max(0.3, deadline.timeIntervalSinceNow)
        )
        deliveryQueue.async { [self] in
            let outcome = Self.sendOpenEvent(url: url, processID: processID, timeout: timeout)
            DispatchQueue.main.async { [self] in
                let decision = LinkDeliveryPipelinePolicy.classifyAppleEventStatus(
                    transportStatus: outcome.transportStatus,
                    replyErrorNumber: outcome.replyErrorNumber,
                    isTerminated: application.isTerminated,
                    isFinishedLaunching: application.isFinishedLaunching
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

    /// The way every other app opens links. It needs no permission, but macOS finds the process by its app.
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
                delivery.completion(error.map { .failed($0.localizedDescription) } ?? .delivered)
            }
        }
    }

    private struct Delivery {
        var urls: [URL]
        var application: NSRunningApplication
        var appName: String
        var startTime = Date()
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

    /// Waits for the user if macOS has to ask, so never call it on the main thread.
    private static func automationPermission(for processID: pid_t, asksUser: Bool) -> AutomationPermission {
        let target = NSAppleEventDescriptor(processIdentifier: processID)
        guard let address = target.aeDesc else {
            return .undecided
        }
        let status = AEDeterminePermissionToAutomateTarget(
            address,
            AEEventClass(typeWildCard),
            AEEventID(typeWildCard),
            asksUser
        )
        switch status {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        default: return .undecided
        }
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
                options: [.waitForReply],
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
