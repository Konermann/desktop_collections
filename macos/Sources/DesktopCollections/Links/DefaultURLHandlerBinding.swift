import Foundation

/// Makes this app the one that gets some types of links, or gives them back.
final class DefaultURLHandlerBinding {
    private struct Request {
        let scheme: String
        let application: URL
        let identifier: String
    }

    private let schemes: [String]
    private let registry: LinkTypeRegistry
    private var changeState = URLHandlerChangeState()

    init(schemes: [String], registry: LinkTypeRegistry = .system) {
        self.schemes = schemes
        self.registry = registry
    }

    var canChange: Bool {
        changeState.canBeginChange
    }

    /// The types that another app can open as well. macOS sends all others here in any case.
    var sharedSchemes: [String] {
        schemes.filter { scheme in
            registry.applications(scheme).contains { !RoutedApplicationPathPolicy.isDesktopCollections($0) }
        }
    }

    func prepare() {
        registry.register(registry.ownApplication)
    }

    func defaultApplicationURL(for scheme: String) -> URL? {
        registry.defaultApplication(scheme)
    }

    func isCurrentApplicationHandler(for scheme: String) -> Bool {
        guard let identifier = Bundle(url: registry.ownApplication)?.bundleIdentifier else {
            return false
        }
        return defaultBundleIdentifier(for: scheme) == identifier
    }

    func pendingControlState() -> LinkRoutingControlState? {
        changeState.pendingControlState(
            enablingStatus: "Asking macOS for these links...",
            disablingStatus: "Giving these links back..."
        )
    }

    func takeOver(stateDidChange: @escaping () -> Void, completion: @escaping (Error?) -> Void) {
        change(
            to: Dictionary(uniqueKeysWithValues: schemes.map { ($0, registry.ownApplication) }),
            routingEnabled: true,
            stateDidChange: stateDidChange,
            completion: completion
        )
    }

    /// - Parameter applications: The app for each scheme. Types without one stay as they are.
    func giveBack(
        to applications: [String: URL],
        stateDidChange: @escaping () -> Void,
        completion: @escaping (Error?) -> Void
    ) {
        change(to: applications, routingEnabled: false, stateDidChange: stateDidChange, completion: completion)
    }

    private func change(
        to applications: [String: URL],
        routingEnabled: Bool,
        stateDidChange: @escaping () -> Void,
        completion: @escaping (Error?) -> Void
    ) {
        guard changeState.begin(routingEnabled: routingEnabled) else {
            return
        }
        stateDidChange()
        assign(applications) { [weak self] error in
            guard let self else {
                return
            }
            changeState.finish()
            stateDidChange()
            completion(error)
        }
    }

    private func assign(_ applications: [String: URL], completion: @escaping (Error?) -> Void) {
        var requests: [Request] = []
        for scheme in schemes {
            guard let application = applications[scheme]?.standardizedFileURL else {
                continue
            }
            guard let identifier = Bundle(url: application)?.bundleIdentifier else {
                completion(DefaultURLHandlerError.missingBundleIdentifier(application))
                return
            }
            requests.append(Request(scheme: scheme, application: application, identifier: identifier))
        }
        Set(requests.map(\.application)).forEach(registry.register)
        send(requests[...], of: requests, completion: completion)
    }

    /// One request can change several types, for example `http` and `https`. macOS refuses the second one
    /// then, so this looks before each request whether it is still needed.
    private func send(
        _ waiting: ArraySlice<Request>,
        of requests: [Request],
        firstError: Error? = nil,
        completion: @escaping (Error?) -> Void
    ) {
        guard let index = waiting.firstIndex(where: { !isDone($0) }) else {
            // Decided at the end, because macOS can report a problem and change the app nevertheless.
            let missing = requests.first { !isDone($0) }
            completion(missing.map { firstError ?? DefaultURLHandlerError.didNotChange($0.scheme) })
            return
        }
        let request = waiting[index]
        registry.setDefaultApplication(request.application, request.scheme) { [weak self] error in
            DispatchQueue.main.asyncAfter(deadline: .now() + (self?.registry.settlingTime ?? 0)) {
                guard let self else {
                    return
                }
                if let error {
                    self.log(error, for: request)
                }
                self.send(
                    waiting[(index + 1)...],
                    of: requests,
                    firstError: firstError ?? error,
                    completion: completion
                )
            }
        }
    }

    private func isDone(_ request: Request) -> Bool {
        defaultBundleIdentifier(for: request.scheme) == request.identifier
    }

    private func defaultBundleIdentifier(for scheme: String) -> String? {
        registry.defaultApplication(scheme).flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    private func log(_ error: Error, for request: Request) {
        let error = error as NSError
        let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        desktopCollectionsDebugLog(
            "default handler request scheme=\(request.scheme) target=\(request.identifier) " +
                "error=\(error.domain):\(error.code) underlying=" +
                "\(underlying?.domain ?? "none"):\(underlying?.code ?? 0)",
            category: "Links"
        )
    }
}

private enum DefaultURLHandlerError: LocalizedError {
    case missingBundleIdentifier(URL)
    case didNotChange(String)

    var errorDescription: String? {
        switch self {
        case .missingBundleIdentifier(let application):
            "\(application.lastPathComponent) has no bundle identifier."
        case .didNotChange(let scheme):
            "macOS did not change the app for \(scheme) links."
        }
    }
}
