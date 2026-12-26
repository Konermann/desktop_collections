import AppKit
import Foundation

struct CodeEditorResolution {
    var application: RoutedApplicationResolution
    var urlScheme: String
    var source: CodeEditorCandidateSource
    var runningApplication: NSRunningApplication?
    var hasCollectionWindow: Bool

    var reference: RoutedApplicationReference { application.reference }
    var launchURL: URL { application.launchURL }
    var key: String { application.key }

    var policyCandidate: CodeEditorRoutingCandidate {
        CodeEditorRoutingCandidate(
            reference: reference,
            source: source,
            hasCollectionWindow: hasCollectionWindow,
            isRunning: runningApplication != nil
        )
    }
}

final class CodeEditorResolver {
    private static let sampleLink = URL(string: "vscode://file/Applications")!

    private unowned let app: AppCoordinator
    private let applicationResolver: RoutedApplicationResolver
    /// The editor that macOS uses for links. Tests replace it, so that they never open a real one.
    var defaultEditorURL: () -> URL? = { NSWorkspace.shared.urlForApplication(toOpen: sampleLink) }

    init(app: AppCoordinator, applicationResolver: RoutedApplicationResolver) {
        self.app = app
        self.applicationResolver = applicationResolver
    }

    func preferredEditor(for configuration: DesktopConfiguration) -> CodeEditorResolution? {
        var candidates: [CodeEditorResolution] = []
        if let explicit = configuration.preferredCodeEditor,
           let editor = resolve(explicit, source: .explicitOverride, configuration: configuration) {
            candidates.append(editor)
        }

        let collectionApps = app.settings.switcherCollectionApps ?? [:]
        candidates.append(contentsOf: (collectionApps[configuration.id.uuidString] ?? []).compactMap {
            resolve($0, source: .assignedCollection, configuration: configuration)
        })
        candidates.append(contentsOf: (collectionApps[AppCoordinator.switcherQuickAccessKey] ?? []).compactMap {
            resolve($0, source: .quickAccess, configuration: configuration)
        })
        if let fallback = baselineEditor(configuration: configuration) {
            candidates.append(fallback)
        }

        let resolvedCandidates = deduplicated(candidates)
        guard let selected = CodeEditorRoutingPolicy.preferredCandidate(
            from: resolvedCandidates.map { $0.policyCandidate }
        ) else {
            return nil
        }
        return resolvedCandidates.first { candidate in
            candidate.reference == selected.reference && candidate.source == selected.source
        }
    }

    func availableEditors(for configuration: DesktopConfiguration) -> [CodeEditorResolution] {
        var references = (app.settings.switcherCollectionApps ?? [:]).values.joined().map {
            RoutedApplicationReference(id: $0.id, name: $0.name, bundlePath: nil)
        }
        references.append(contentsOf: app.settings.configurations.compactMap(\.preferredCodeEditor))
        if let fallback = app.settings.codeLinkRoutingFallbackEditor {
            references.append(fallback)
        }
        references.append(contentsOf: registeredEditorApplicationURLs().map {
            applicationResolver.reference(for: $0)
        })
        references.append(contentsOf: app.switcherCoordinator.appIdentityCacheController
            .parallShortcutApps().map {
                RoutedApplicationReference(
                    id: $0.bundleID,
                    name: $0.displayName,
                    bundlePath: $0.bundlePath
                )
            })

        return deduplicated(references.compactMap {
            resolve($0, source: .fallback, configuration: configuration)
        }).sorted {
            $0.reference.name.localizedStandardCompare($1.reference.name) == .orderedAscending
        }
    }

    func currentSystemEditor(configuration: DesktopConfiguration) -> CodeEditorResolution? {
        guard let applicationURL = defaultEditorURL(),
              !RoutedApplicationPathPolicy.isDesktopCollections(applicationURL) else {
            return nil
        }
        return resolve(
            applicationResolver.reference(for: applicationURL),
            source: .fallback,
            configuration: configuration
        )
    }

    func baselineEditor(configuration: DesktopConfiguration) -> CodeEditorResolution? {
        if let current = currentSystemEditor(configuration: configuration) {
            return current
        }
        if let stored = app.settings.codeLinkRoutingFallbackEditor,
           let editor = resolve(stored, source: .fallback, configuration: configuration) {
            return editor
        }
        return availableEditorExcludingDesktopCollections(configuration: configuration)
    }

    private func availableEditorExcludingDesktopCollections(
        configuration: DesktopConfiguration
    ) -> CodeEditorResolution? {
        return registeredEditorApplicationURLs()
            .filter { !RoutedApplicationPathPolicy.isDesktopCollections($0) }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            .compactMap {
                resolve(
                    applicationResolver.reference(for: $0),
                    source: .fallback,
                    configuration: configuration
                )
            }.first
    }

    private func resolve(
        _ knownApp: SwitcherKnownApp,
        source: CodeEditorCandidateSource,
        configuration: DesktopConfiguration
    ) -> CodeEditorResolution? {
        guard let application = applicationResolver.resolve(knownApp) else {
            return nil
        }
        return resolve(application, source: source, configuration: configuration)
    }

    private func resolve(
        _ reference: RoutedApplicationReference,
        source: CodeEditorCandidateSource,
        configuration: DesktopConfiguration
    ) -> CodeEditorResolution? {
        guard let application = applicationResolver.resolve(reference) else {
            return nil
        }
        return resolve(application, source: source, configuration: configuration)
    }

    private func resolve(
        _ application: RoutedApplicationResolution,
        source: CodeEditorCandidateSource,
        configuration: DesktopConfiguration
    ) -> CodeEditorResolution? {
        guard let urlScheme = CodeEditorURLScheme.preferredDeclaredScheme(
            in: applicationResolver.declaredURLSchemes(for: application)
        ) else {
            return nil
        }
        let runningApplication = applicationResolver.runningApplication(for: application)
        let hasCollectionWindow = runningApplication.map {
            app.collectionWindowController.windowPresence(for: $0, in: configuration) == .present
        } ?? false
        return CodeEditorResolution(
            application: application,
            urlScheme: urlScheme,
            source: source,
            runningApplication: runningApplication,
            hasCollectionWindow: hasCollectionWindow
        )
    }

    private func deduplicated(_ candidates: [CodeEditorResolution]) -> [CodeEditorResolution] {
        var candidatesByKey: [String: CodeEditorResolution] = [:]
        for candidate in candidates {
            if let existing = candidatesByKey[candidate.key],
               existing.source >= candidate.source {
                continue
            }
            candidatesByKey[candidate.key] = candidate
        }
        return Array(candidatesByKey.values)
    }

    private func registeredEditorApplicationURLs() -> [URL] {
        CodeEditorURLScheme.supportedSchemes.flatMap { scheme -> [URL] in
            guard let sampleURL = URL(string: "\(scheme)://file/Applications") else {
                return []
            }
            return NSWorkspace.shared.urlsForApplications(toOpen: sampleURL)
        }
    }
}
