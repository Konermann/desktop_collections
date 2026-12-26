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

    func handle(_ url: URL, in configuration: DesktopConfiguration?, completion: @escaping () -> Void) {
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
            let configuration = try targetConfiguration(for: request, clickedIn: configuration)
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
            ) { [weak self] result in
                if result.succeeded {
                    self?.app.setStatus(
                        "Opened \(resolution.reference.name) for \(configuration.name)."
                    )
                } else {
                    self?.app.linkAlertController.report(
                        url,
                        "\(resolution.reference.name) did not open it. \(result.problem)"
                    )
                }
                completion()
            }
        } catch {
            app.linkAlertController.report(url, error)
            completion()
        }
    }

    private func targetConfiguration(
        for request: DesktopCollectionsLinkRequest,
        clickedIn current: DesktopConfiguration?
    ) throws -> DesktopConfiguration {
        let configuration = request.collectionID.map { id in
            app.settings.configurations.first { $0.id == id }
        } ?? current
        guard let configuration else {
            throw IncomingLinkError.unknownCollection
        }
        return configuration
    }
}
