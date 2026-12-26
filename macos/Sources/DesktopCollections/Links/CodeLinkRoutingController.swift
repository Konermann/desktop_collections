import AppKit

/// Opens the links of VS Code, VSCodium and Cursor in the editor of the collection.
final class CodeLinkRoutingController {
    private unowned let app: AppCoordinator
    let resolver: CodeEditorResolver
    private let deliveryService: ApplicationLinkDeliveryService
    private let defaultHandler: DefaultURLHandlerBinding

    init(
        app: AppCoordinator,
        applicationResolver: RoutedApplicationResolver,
        deliveryService: ApplicationLinkDeliveryService,
        registry: LinkTypeRegistry = .system
    ) {
        self.app = app
        self.deliveryService = deliveryService
        resolver = CodeEditorResolver(app: app, applicationResolver: applicationResolver, registry: registry)
        defaultHandler = DefaultURLHandlerBinding(schemes: CodeEditorURLScheme.supportedSchemes, registry: registry)
    }

    // MARK: Opening links

    func handle(_ url: URL, in configuration: DesktopConfiguration?, completion: @escaping () -> Void) {
        do {
            try IncomingLinkPolicy.validateVSCodeURL(
                url,
                sanitizationEnabled: app.settings.sanitizeIncomingAppLinks ?? true
            )
        } catch IncomingLinkError.unsafeVSCodeLink {
            // Sign-ins, installs and clones arrive this way, so refusing them would break them.
            app.linkAlertController.ask(
                url,
                title: "Open this link in your editor?",
                detail: "It asks the editor or one of its extensions to do something. Open it only if you expected it."
            ) { [weak self] in
                self?.route(url, in: configuration) {}
            }
            completion()
            return
        } catch {
            app.linkAlertController.report(url, error)
            completion()
            return
        }
        route(url, in: configuration, completion: completion)
    }

    private func route(_ url: URL, in configuration: DesktopConfiguration?, completion: @escaping () -> Void) {
        guard let configuration = configuration ?? app.settings.configurations.first,
              let editor = resolver.preferredEditor(for: url, in: configuration) else {
            app.linkAlertController.report(url, "No editor for this link is installed.")
            completion()
            return
        }

        desktopCollectionsDebugLog(
            "routing editor link collection=\(configuration.name) app=\(editor.reference.name)",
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

    private func deliver(
        _ url: URL,
        with editor: CodeEditorResolution,
        configuration: DesktopConfiguration,
        allowFallback: Bool,
        completion: @escaping () -> Void
    ) {
        guard let deliveryURL = CodeEditorURLScheme.deliveryURL(for: url, editorSchemes: editor.schemes) else {
            app.linkAlertController.report(url, "\(editor.reference.name) does not support it.")
            completion()
            return
        }
        deliveryService.deliver(
            [deliveryURL],
            to: editor.application,
            in: configuration
        ) { [weak self] result in
            guard let self else {
                completion()
                return
            }
            if result.succeeded {
                app.setStatus("Opened the link in \(editor.reference.name).")
                completion()
                return
            }
            if allowFallback,
               let fallback = resolver.fallbackEditor(for: url, in: configuration),
               fallback.key != editor.key {
                desktopCollectionsDebugLog(
                    "editor link failed app=\(editor.reference.name); trying fallback=\(fallback.reference.name)",
                    category: "Links"
                )
                deliver(
                    url,
                    with: fallback,
                    configuration: configuration,
                    allowFallback: false,
                    completion: completion
                )
                return
            }
            app.linkAlertController.report(url, "\(editor.reference.name) did not open it. \(result.problem)")
            completion()
        }
    }

    // MARK: Getting links

    func prepareForRuntime() {
        defaultHandler.prepare()
        if isWanted {
            applySetting()
        }
    }

    func applySetting() {
        guard isWanted != isActive else {
            return
        }
        isWanted ? takeOver() : giveBack()
    }

    func setRoutingEnabled(_ enabled: Bool) {
        app.settings.codeLinkRoutingEnabled = enabled
        app.saveSettings()
        enabled ? takeOver() : giveBack()
    }

    private var isWanted: Bool {
        app.settings.codeLinkRoutingEnabled ?? true
    }

    /// Links that only this app can open do not count, because macOS sends them here in any case.
    private var isActive: Bool {
        let schemes = defaultHandler.sharedSchemes
        return schemes.isEmpty ? isWanted : schemes.allSatisfy(defaultHandler.isCurrentApplicationHandler)
    }

    func controlState() -> LinkRoutingControlState {
        if let pendingState = defaultHandler.pendingControlState() {
            return pendingState
        }
        let schemes = defaultHandler.sharedSchemes
        let otherEditors = selectedConfiguration.map { configuration in
            schemes.compactMap { resolver.currentEditor(for: $0, in: configuration) }
        } ?? []
        return LinkRoutingControlState(
            isActive: isActive,
            canChange: defaultHandler.canChange,
            statusText: LinkRoutingControlState.statusText(
                otherApps: names(of: otherEditors),
                isPartial: schemes.contains(where: defaultHandler.isCurrentApplicationHandler)
            )
        )
    }

    private var selectedConfiguration: DesktopConfiguration? {
        app.settings.configurations.first { $0.id == app.settings.selectedConfigurationID }
    }

    private func names(of editors: [CodeEditorResolution]) -> [String] {
        var known: Set<String> = []
        return editors.filter { known.insert($0.key).inserted }.map(\.reference.name)
    }

    private func takeOver() {
        guard defaultHandler.canChange, let configuration = selectedConfiguration else {
            return
        }
        for scheme in CodeEditorURLScheme.supportedSchemes {
            if let current = resolver.currentEditor(for: scheme, in: configuration) {
                app.settings.setPreviousEditor(current.reference, for: scheme)
            }
        }
        app.saveSettings()
        defaultHandler.takeOver(stateDidChange: refreshSettings) { [weak self] error in
            self?.didChange(error, message: "Editor links follow your collections now.")
        }
    }

    private func giveBack() {
        guard defaultHandler.canChange, let configuration = selectedConfiguration else {
            return
        }
        let editors = defaultHandler.sharedSchemes.compactMap { scheme in
            resolver.previousEditor(for: scheme, in: configuration).map { (scheme, $0) }
        }
        let names = names(of: editors.map(\.1))
        defaultHandler.giveBack(
            to: Dictionary(uniqueKeysWithValues: editors.map { ($0, $1.launchURL) }),
            stateDidChange: refreshSettings
        ) { [weak self] error in
            self?.didChange(error, message: names.isEmpty
                ? "Editor links no longer follow your collections."
                : "Editor links open in \(names.listed) again.")
        }
    }

    private func refreshSettings() {
        app.settingsWindowCoordinator.refreshIfVisible()
    }

    private func didChange(_ error: Error?, message: String) {
        app.setStatus(
            error.map { "Could not change the app for editor links: \($0.localizedDescription)" } ?? message,
            isError: error != nil
        )
    }
}
