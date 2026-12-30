import AppKit
import Foundation

struct CodeEditorResolution {
    var application: RoutedApplicationResolution
    /// The links that this editor opens itself.
    var schemes: Set<String>
    var source: CodeEditorCandidateSource
    var runningApplication: NSRunningApplication?
    var hasCollectionWindow: Bool

    var reference: RoutedApplicationReference { application.reference }
    var launchURL: URL { application.launchURL }
    var key: String { application.key }

    var policyCandidate: CodeEditorRoutingCandidate {
        CodeEditorRoutingCandidate(
            reference: reference,
            schemes: schemes,
            source: source,
            hasCollectionWindow: hasCollectionWindow,
            isRunning: runningApplication != nil
        )
    }
}

final class CodeEditorResolver {
    private unowned let app: AppCoordinator
    private let applicationResolver: RoutedApplicationResolver
    private let registry: LinkTypeRegistry

    init(app: AppCoordinator, applicationResolver: RoutedApplicationResolver, registry: LinkTypeRegistry) {
        self.app = app
        self.applicationResolver = applicationResolver
        self.registry = registry
    }

    func preferredEditor(for link: URL, in configuration: DesktopConfiguration) -> CodeEditorResolution? {
        preferredEditor(for: link, among: assignedEditors(in: configuration), in: configuration)
    }

    private func assignedEditors(in configuration: DesktopConfiguration) -> [CodeEditorResolution] {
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
        return candidates
    }

    private func preferredEditor(
        for link: URL,
        among assigned: [CodeEditorResolution],
        in configuration: DesktopConfiguration
    ) -> CodeEditorResolution? {
        let fallback = [fallbackEditor(for: link, in: configuration)].compactMap { $0 }
        let resolvedCandidates = deduplicated(assigned + fallback)
        guard let selected = CodeEditorRoutingPolicy.preferredCandidate(
            from: resolvedCandidates.map { $0.policyCandidate },
            for: link
        ) else {
            return nil
        }
        return resolvedCandidates.first { candidate in
            candidate.reference == selected.reference && candidate.source == selected.source
        }
    }

    /// The editor of a collection without a choice. Nothing if the kinds of links go to different ones.
    func automaticEditor(for configuration: DesktopConfiguration) -> CodeEditorResolution? {
        var configuration = configuration
        configuration.preferredCodeEditor = nil
        let assigned = assignedEditors(in: configuration)
        let editors = CodeEditorURLScheme.supportedSchemes
            .compactMap { URL(string: "\($0)://file/") }
            .map { preferredEditor(for: $0, among: assigned, in: configuration) }
        return editors.allSatisfy { $0?.key == editors[0]?.key } ? editors[0] : nil
    }

    func availableEditors(for configuration: DesktopConfiguration) -> [CodeEditorResolution] {
        var references = (app.settings.switcherCollectionApps ?? [:]).values.joined().map {
            RoutedApplicationReference(id: $0.id, name: $0.name, bundlePath: nil)
        }
        references.append(contentsOf: app.settings.configurations.compactMap(\.preferredCodeEditor))
        references.append(contentsOf: app.settings.previousEditors)
        references.append(contentsOf: CodeEditorURLScheme.supportedSchemes.flatMap(registry.applications).map {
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

    /// The app that opens these links now, unless it is this one.
    func currentEditor(for scheme: String, in configuration: DesktopConfiguration) -> CodeEditorResolution? {
        registry.defaultApplication(scheme).flatMap {
            resolve(applicationResolver.reference(for: $0), source: .fallback, configuration: configuration)
        }
    }

    /// The app that opens these links without this one.
    func previousEditor(for scheme: String, in configuration: DesktopConfiguration) -> CodeEditorResolution? {
        if let current = currentEditor(for: scheme, in: configuration) {
            return current
        }
        if let stored = app.settings.previousEditor(for: scheme),
           let editor = resolve(stored, source: .fallback, configuration: configuration) {
            return editor
        }
        return registry.applications(scheme)
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            .lazy
            .compactMap { [self] in
                resolve(applicationResolver.reference(for: $0), source: .fallback, configuration: configuration)
            }
            .first
    }

    /// For a collection without an editor, and if the chosen one does not start.
    func fallbackEditor(for link: URL, in configuration: DesktopConfiguration) -> CodeEditorResolution? {
        let scheme = link.scheme?.lowercased() ?? ""
        let others = CodeEditorURLScheme.supportedSchemes.filter { $0 != scheme }
        return ([scheme] + others).lazy.compactMap { [self] in previousEditor(for: $0, in: configuration) }.first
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
        let schemes = applicationResolver.declaredURLSchemes(for: application)
        guard CodeEditorURLScheme.preferredDeclaredScheme(in: schemes) != nil else {
            return nil
        }
        let runningApplication = applicationResolver.runningApplication(for: application)
        let hasCollectionWindow = runningApplication.map {
            app.collectionWindowController.windowPresence(for: $0, in: configuration) == .present
        } ?? false
        return CodeEditorResolution(
            application: application,
            schemes: schemes,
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
}
