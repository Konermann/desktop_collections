import Foundation

final class ApplicationLinkRoutingController {
    private unowned let app: AppCoordinator
    private let resolver: RoutedApplicationResolver
    private let deliveryService: ApplicationLinkDeliveryService

    init(
        app: AppCoordinator,
        resolver: RoutedApplicationResolver,
        deliveryService: ApplicationLinkDeliveryService
    ) {
        self.app = app
        self.resolver = resolver
        self.deliveryService = deliveryService
    }

    func handle(_ url: URL, completion: @escaping () -> Void) {
        do {
            let request = try IncomingLinkPolicy.parseDesktopCollectionsLink(url)
            let targets = app.settings.appLinkTargets ?? []
            try IncomingLinkPolicy.validateKnownTargets(
                request,
                routeIDs: Set(targets.map(\.id)),
                collectionIDs: Set(app.settings.configurations.map(\.id))
            )
            guard let target = targets.first(where: { $0.id == request.routeID }),
                  let resolution = resolver.resolve(target.application) else {
                throw IncomingLinkError.unknownRoute
            }
            let configuration = try targetConfiguration(for: request)
            try IncomingLinkPolicy.validateGenericPayload(
                request.payloadURL,
                declaredSchemes: resolver.declaredURLSchemes(for: resolution),
                sanitizationEnabled: app.settings.sanitizeIncomingAppLinks ?? true
            )

            desktopCollectionsDebugLog(
                "routing application link route=\(request.routeID.uuidString) app=\(resolution.reference.name) collection=\(configuration.name) payload=\(request.payloadURL != nil)",
                category: "Links"
            )
            deliveryService.deliver(
                request.payloadURL.map { [$0] } ?? [],
                to: resolution,
                in: configuration
            ) { [weak self] succeeded in
                if succeeded {
                    self?.app.setStatus(
                        "Opened \(resolution.reference.name) for \(configuration.name)."
                    )
                } else {
                    self?.app.setStatus(
                        "Could not open \(resolution.reference.name) for \(configuration.name).",
                        isError: true
                    )
                }
                completion()
            }
        } catch {
            reject(error)
            completion()
        }
    }

    private func targetConfiguration(
        for request: DesktopCollectionsLinkRequest
    ) throws -> DesktopConfiguration {
        let targetID = request.collectionID ?? app.settings.selectedConfigurationID
        guard let targetID,
              let configuration = app.settings.configurations.first(where: { $0.id == targetID }) else {
            throw IncomingLinkError.unknownCollection
        }
        return configuration
    }

    private func reject(_ error: Error) {
        let reason = (error as? LocalizedError)?.errorDescription ?? "The link is invalid."
        desktopCollectionsDebugLog("rejected application link reason=\(reason)", category: "Links")
        app.setStatus("Rejected application link: \(reason)", isError: true)
    }
}
