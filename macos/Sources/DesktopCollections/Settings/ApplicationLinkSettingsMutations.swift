import Foundation

struct ApplicationLinkReferenceRemovalResult {
    var codeEditorOverrides: Int
    var appLinkTargets: Int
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
        if referenceMatches(settings.codeLinkRoutingFallbackEditor, id: id) {
            settings.codeLinkRoutingFallbackEditor = nil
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
