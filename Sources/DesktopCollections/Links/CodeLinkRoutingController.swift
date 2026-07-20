import AppKit
import Foundation

final class CodeLinkRoutingController {
    private unowned let app: AppCoordinator
    let resolver: CodeEditorResolver
    private let deliveryService: ApplicationLinkDeliveryService
    private let defaultHandlerService = DefaultURLHandlerService(schemes: ["vscode"])
    private var isChangingDefaultHandler = false
    private var pendingRoutingEnabledState: Bool?

    init(
        app: AppCoordinator,
        applicationResolver: RoutedApplicationResolver,
        deliveryService: ApplicationLinkDeliveryService
    ) {
        self.app = app
        self.deliveryService = deliveryService
        resolver = CodeEditorResolver(app: app, applicationResolver: applicationResolver)
    }

    func prepareForRuntime() {
        defaultHandlerService.register(Bundle.main.bundleURL)
        guard app.settings.codeLinkRoutingEnabled ?? true,
              !defaultHandlerService.isDefaultHandler(Bundle.main.bundleURL, for: "vscode") else {
            return
        }
        enableRouting()
    }

    func handle(_ url: URL, completion: @escaping () -> Void) {
        do {
            try IncomingLinkPolicy.validateVSCodeURL(
                url,
                sanitizationEnabled: app.settings.sanitizeIncomingAppLinks ?? true
            )
        } catch {
            reject(error)
            completion()
            return
        }

        guard let configuration = selectedConfiguration,
              let editor = resolver.preferredEditor(for: configuration) else {
            app.setStatus("No VS Code application is available for the selected collection.", isError: true)
            completion()
            return
        }

        desktopCollectionsDebugLog(
            "routing VS Code link collection=\(configuration.name) app=\(editor.reference.name)",
            category: "Links"
        )
        deliver(
            url,
            with: editor,
            configuration: configuration,
            allowFallback: true,
            completion: completion
        )
    }

    func controlState() -> LinkRoutingControlState {
        if let pendingRoutingEnabledState {
            return LinkRoutingControlState(
                isActive: pendingRoutingEnabledState,
                canChange: false,
                statusText: pendingRoutingEnabledState
                    ? "Enabling collection-aware VS Code links..."
                    : "Restoring the previous VS Code link handler..."
            )
        }
        let isActive = defaultHandlerService.isDefaultHandler(
            Bundle.main.bundleURL,
            for: "vscode"
        )
        let statusText: String
        if isActive {
            statusText = "Active. VS Code links follow the editor preference of the selected collection."
        } else if let configuration = selectedConfiguration,
                  let fallback = resolver.baselineEditor(configuration: configuration) {
            statusText = "Inactive. VS Code links currently open with \(fallback.reference.name)."
        } else {
            statusText = "Inactive. No previous VS Code handler is available."
        }
        return LinkRoutingControlState(
            isActive: isActive,
            canChange: !isChangingDefaultHandler,
            statusText: statusText
        )
    }

    func setRoutingEnabled(_ enabled: Bool) {
        app.settings.codeLinkRoutingEnabled = enabled
        app.saveSettings()
        enabled ? enableRouting() : disableRouting()
    }

    private var selectedConfiguration: DesktopConfiguration? {
        guard let selectedID = app.settings.selectedConfigurationID else {
            return nil
        }
        return app.settings.configurations.first { $0.id == selectedID }
    }

    private func deliver(
        _ url: URL,
        with editor: CodeEditorResolution,
        configuration: DesktopConfiguration,
        allowFallback: Bool,
        completion: @escaping () -> Void
    ) {
        guard let deliveryURL = CodeEditorURLScheme.deliveryURL(
            for: url,
            targetScheme: editor.urlScheme
        ) else {
            app.setStatus("Could not prepare the VS Code link for \(editor.reference.name).", isError: true)
            completion()
            return
        }
        deliveryService.deliver(
            [deliveryURL],
            to: editor.application,
            in: configuration
        ) { [weak self] succeeded in
            guard let self else {
                completion()
                return
            }
            if succeeded {
                self.app.setStatus("Opened the VS Code link with \(editor.reference.name).")
                completion()
                return
            }
            if allowFallback,
               let fallback = self.resolver.baselineEditor(configuration: configuration),
               fallback.key != editor.key {
                desktopCollectionsDebugLog(
                    "VS Code route failed app=\(editor.reference.name); trying fallback=\(fallback.reference.name)",
                    category: "Links"
                )
                self.deliver(
                    url,
                    with: fallback,
                    configuration: configuration,
                    allowFallback: false,
                    completion: completion
                )
                return
            }
            self.app.setStatus(
                "Could not open the VS Code link with \(editor.reference.name).",
                isError: true
            )
            completion()
        }
    }

    private func enableRouting() {
        guard !isChangingDefaultHandler, let configuration = selectedConfiguration else {
            return
        }
        if let current = resolver.currentSystemEditor(configuration: configuration) {
            app.settings.codeLinkRoutingFallbackEditor = current.reference
            app.saveSettings()
        }
        setDefaultHandler(to: Bundle.main.bundleURL, routingEnabled: true) { [weak self] error in
            guard let self else {
                return
            }
            self.app.setStatus(
                error.map { "Could not enable VS Code link routing: \($0.localizedDescription)" } ??
                    "Collection-aware VS Code link routing enabled.",
                isError: error != nil
            )
        }
    }

    private func disableRouting() {
        guard !isChangingDefaultHandler,
              let configuration = selectedConfiguration,
            let fallback = resolver.baselineEditor(configuration: configuration) else {
            app.setStatus("No previous VS Code handler is available to restore.", isError: true)
            app.codeLinkSettingsController.refreshRoutingState()
            return
        }
        setDefaultHandler(to: fallback.launchURL, routingEnabled: false) { [weak self] error in
            guard let self else {
                return
            }
            self.app.setStatus(
                error.map { "Could not restore \(fallback.reference.name): \($0.localizedDescription)" } ??
                    "Restored \(fallback.reference.name) as the VS Code link handler.",
                isError: error != nil
            )
        }
    }

    private func setDefaultHandler(
        to applicationURL: URL,
        routingEnabled: Bool,
        completion: @escaping (Error?) -> Void
    ) {
        isChangingDefaultHandler = true
        pendingRoutingEnabledState = routingEnabled
        app.codeLinkSettingsController.refreshRoutingState()
        defaultHandlerService.setDefaultHandlers(to: applicationURL) { [weak self] error in
            self?.isChangingDefaultHandler = false
            self?.pendingRoutingEnabledState = nil
            self?.app.codeLinkSettingsController.refreshRoutingState()
            completion(error)
        }
    }

    private func reject(_ error: Error) {
        let reason = (error as? LocalizedError)?.errorDescription ?? "The link is invalid."
        desktopCollectionsDebugLog("rejected VS Code link reason=\(reason)", category: "Links")
        app.setStatus("Rejected VS Code link: \(reason)", isError: true)
    }
}
