import Foundation

extension SettingsService {
    @discardableResult
    func addConfiguration(displays: [DisplayInfo], selectedConfiguration: DesktopConfiguration?) -> DesktopConfiguration {
        let defaultCollectionCount = SettingsStore.defaultCollectionCount(displays: displays)
        let collectionIndex = current.configurations.count
        let assignments: [String: Int]
        if collectionIndex < defaultCollectionCount {
            assignments = SettingsStore.defaultAssignments(
                displays: displays,
                collectionIndex: collectionIndex,
                collectionCount: defaultCollectionCount
            )
        } else {
            assignments = selectedConfiguration?.assignments ?? [:]
        }

        let configuration = DesktopConfiguration(
            id: UUID(),
            name: "Collection \(current.configurations.count + 1)",
            assignments: assignments
        )
        current.configurations.append(configuration)
        current.selectedConfigurationID = configuration.id
        return configuration
    }

    func removeConfiguration(at index: Int) throws {
        guard current.configurations.count > 1 else {
            throw SettingsMutationError.cannotRemoveLastCollection
        }
        guard current.configurations.indices.contains(index) else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        current.configurations.remove(at: index)
        current.selectedConfigurationID = current.configurations.first?.id
    }

    func selectConfiguration(at index: Int) throws -> DesktopConfiguration {
        guard current.configurations.indices.contains(index) else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        let configuration = current.configurations[index]
        current.selectedConfigurationID = configuration.id
        return configuration
    }

    func selectConfiguration(id: UUID) throws {
        guard current.configurations.contains(where: { $0.id == id }) else {
            throw SettingsMutationError.invalidCollectionIndex
        }
        current.selectedConfigurationID = id
    }

    @discardableResult
    func ensureSelectedConfiguration() -> Int? {
        if let selectedID = current.selectedConfigurationID,
           let index = current.configurations.firstIndex(where: { $0.id == selectedID }) {
            return index
        }

        current.selectedConfigurationID = current.configurations.first?.id
        return current.configurations.isEmpty ? nil : 0
    }

    @discardableResult
    func moveConfiguration(from sourceIndex: Int, to proposedDestinationIndex: Int) throws -> DesktopConfiguration {
        guard current.configurations.indices.contains(sourceIndex) else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        let movedConfiguration = current.configurations.remove(at: sourceIndex)
        var destinationIndex = proposedDestinationIndex
        if sourceIndex < destinationIndex {
            destinationIndex -= 1
        }
        destinationIndex = max(0, min(destinationIndex, current.configurations.count))

        current.configurations.insert(movedConfiguration, at: destinationIndex)
        current.selectedConfigurationID = movedConfiguration.id
        return movedConfiguration
    }

    @discardableResult
    func renameConfiguration(at index: Int, to name: String) throws -> Bool {
        guard current.configurations.indices.contains(index) else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              current.configurations[index].name != trimmedName else {
            return false
        }

        current.configurations[index].name = trimmedName
        current.selectedConfigurationID = current.configurations[index].id
        return true
    }

    func updateDesktopAssignment(configurationIndex: Int, displayID: String, desktopNumber: Int) throws {
        guard current.configurations.indices.contains(configurationIndex) else {
            throw SettingsMutationError.invalidCollectionIndex
        }
        current.configurations[configurationIndex].assignments[displayID] = desktopNumber
    }

    @discardableResult
    func cycleConfiguration(from currentIndex: Int, delta: Int) throws -> DesktopConfiguration {
        guard !current.configurations.isEmpty else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        let count = current.configurations.count
        let nextIndex = (currentIndex + delta + count) % count
        return try selectConfiguration(at: nextIndex)
    }

    static func addMissingDisplayAssignments(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        let collectionCount = max(settings.configurations.count, SettingsStore.defaultCollectionCount(displays: displays))
        for index in settings.configurations.indices {
            for (displayIndex, display) in displays.enumerated() {
                if settings.configurations[index].assignments[display.id] == nil {
                    settings.configurations[index].assignments[display.id] = SettingsStore.defaultDesktopNumber(
                        displayIndex: displayIndex,
                        collectionIndex: index,
                        collectionCount: collectionCount
                    )
                }
            }
        }
    }

    @discardableResult
    static func resetDesktopAssignments(_ settings: inout AppSettings, displays: [DisplayInfo]) -> Int {
        let collectionCount = max(settings.configurations.count, 1)
        for collectionIndex in settings.configurations.indices {
            settings.configurations[collectionIndex].assignments = SettingsStore.defaultAssignments(
                displays: displays,
                collectionIndex: collectionIndex,
                collectionCount: collectionCount
            )
        }
        return collectionCount
    }
}
