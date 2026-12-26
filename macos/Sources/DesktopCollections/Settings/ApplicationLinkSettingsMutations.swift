import Foundation

struct ApplicationLinkReferenceRemovalResult {
    var codeEditorOverrides: Int
    var appLinkTargets: Int
}

extension AppSettings {
    /// The app that opened these links before this app took over.
    func previousEditor(for scheme: String) -> RoutedApplicationReference? {
        scheme == "vscode" ? codeLinkRoutingFallbackEditor : codeLinkRoutingPreviousEditors?[scheme]
    }

    mutating func setPreviousEditor(_ editor: RoutedApplicationReference?, for scheme: String) {
        guard scheme != "vscode" else {
            codeLinkRoutingFallbackEditor = editor
            return
        }
        var editors = codeLinkRoutingPreviousEditors ?? [:]
        editors[scheme] = editor
        codeLinkRoutingPreviousEditors = editors.isEmpty ? nil : editors
    }

    var previousEditors: [RoutedApplicationReference] {
        CodeEditorURLScheme.supportedSchemes.compactMap(previousEditor)
    }
}

enum ApplicationLinkSettingsMutations {
    static func setPreferredCodeEditor(
        _ editor: RoutedApplicationReference?,
        configurationIndex: Int,
        settings: inout AppSettings
    ) throws {
        guard settings.configurations.indices.contains(configurationIndex) else {
            throw SettingsMutationError.invalidCollectionIndex
        }
        settings.configurations[configurationIndex].preferredCodeEditor = editor
    }

    @discardableResult
    static func addTarget(
        for application: RoutedApplicationReference,
        settings: inout AppSettings
    ) -> AppLinkTarget {
        if let existing = (settings.appLinkTargets ?? []).first(where: {
            $0.application.id == application.id ||
                ($0.application.bundlePath != nil && $0.application.bundlePath == application.bundlePath)
        }) {
            return existing
        }

        let target = AppLinkTarget(id: UUID(), application: application)
        var targets = settings.appLinkTargets ?? []
        targets.append(target)
        settings.appLinkTargets = targets.sorted {
            $0.application.name.localizedCaseInsensitiveCompare($1.application.name) == .orderedAscending
        }
        return target
    }

    static func removeTarget(id: UUID, settings: inout AppSettings) {
        settings.appLinkTargets?.removeAll { $0.id == id }
        if settings.appLinkTargets?.isEmpty == true {
            settings.appLinkTargets = nil
        }
    }

    static func removeReferences(
        toAppID id: String,
        settings: inout AppSettings
    ) -> ApplicationLinkReferenceRemovalResult {
        var editorOverrideCount = 0
        for index in settings.configurations.indices where referenceMatches(
            settings.configurations[index].preferredCodeEditor,
            id: id
        ) {
            settings.configurations[index].preferredCodeEditor = nil
            editorOverrideCount += 1
        }
        for scheme in CodeEditorURLScheme.supportedSchemes
        where referenceMatches(settings.previousEditor(for: scheme), id: id) {
            settings.setPreviousEditor(nil, for: scheme)
            editorOverrideCount += 1
        }

        let targets = settings.appLinkTargets ?? []
        let retainedTargets = targets.filter { !referenceMatches($0.application, id: id) }
        settings.appLinkTargets = retainedTargets.isEmpty ? nil : retainedTargets
        return ApplicationLinkReferenceRemovalResult(
            codeEditorOverrides: editorOverrideCount,
            appLinkTargets: targets.count - retainedTargets.count
        )
    }

    static func referenceMatches(
        _ reference: RoutedApplicationReference?,
        id: String
    ) -> Bool {
        guard let reference else {
            return false
        }
        return reference.id == id || reference.bundlePath == id
    }
}
