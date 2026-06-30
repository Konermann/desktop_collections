import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
@objc func addConfiguration(_ sender: Any?) {
    commitEditing()
    saveFieldsIntoSelectedConfiguration()
    let defaultCollectionCount = SettingsStore.defaultCollectionCount(displays: displays)
    let collectionIndex = settings.configurations.count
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
        name: "Collection \(settings.configurations.count + 1)",
        assignments: assignments
    )
    settings.configurations.append(configuration)
    settings.selectedConfigurationID = configuration.id
    store.save(settings)
    refreshDesktopSpaceCache()
    refreshAll()
}

@objc func removeConfiguration(_ sender: Any?) {
    commitEditing()
    guard settings.configurations.count > 1,
          let index = selectedConfigurationIndex else {
        setStatus("Keep at least one collection.")
        return
    }
    settings.configurations.remove(at: index)
    settings.selectedConfigurationID = settings.configurations.first?.id
    store.save(settings)
    refreshDesktopSpaceCache()
    refreshAll()
}

@objc func refreshDisplays(_ sender: Any?) {
    commitEditing()
    saveFieldsIntoSelectedConfiguration()
    reloadDisplays()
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
    store.save(settings)
    refreshDesktopSpaceCache()
    refreshAll()
    setStatus("Displays refreshed.")
}

@objc func resetCollectionDesktopNumbers(_ sender: Any?) {
    commitEditing()
    reloadDisplays()

    let collectionCount = max(settings.configurations.count, 1)
    for collectionIndex in settings.configurations.indices {
        settings.configurations[collectionIndex].assignments = SettingsStore.defaultAssignments(
            displays: displays,
            collectionIndex: collectionIndex,
            collectionCount: collectionCount
        )
    }

    store.save(settings)
    refreshDesktopSpaceCache()
    refreshAll()
    setStatus("Reset desktop numbers for \(collectionCount) collections.")
}

@objc func saveConfiguration(_ sender: Any?) {
    commitEditing()
    saveFieldsIntoSelectedConfiguration()
    store.save(settings)
    reloadCollectionTable()
    setStatus("Saved.")
}

@objc func applyConfiguration(_ sender: Any?) {
    commitEditing()
    saveFieldsIntoSelectedConfiguration()
    store.save(settings)
    reloadCollectionTable()

    guard let configuration = selectedConfiguration else {
        setStatus("Select a collection first.", isError: true)
        return
    }

    apply(configuration: configuration)
}

func restoreCurrentCollection() {
    guard !isCyclingCollection else {
        return
    }

    commitEditing()
    saveFieldsIntoSelectedConfiguration()
    store.save(settings)

    guard let configuration = selectedConfiguration else {
        setStatus("Select a collection first.", isError: true)
        return
    }

    spacesetsDebugLog("restore current collection \(configuration.name) assignments=\(desktopSummary(for: configuration))", category: "Collections")
    apply(configuration: configuration)
}

@objc func cyclePreviousCollection(_ sender: Any?) {
    cycleCollection(delta: -1)
}

@objc func cycleNextCollection(_ sender: Any?) {
    cycleCollection(delta: 1)
}

func cycleCollection(delta: Int) {
    guard !isCyclingCollection else {
        return
    }

    commitEditing()
    saveFieldsIntoSelectedConfiguration()
    guard !settings.configurations.isEmpty else {
        setStatus("Create a collection first.", isError: true)
        return
    }

    let count = settings.configurations.count
    let currentIndex = selectedConfigurationIndex ?? 0
    let nextIndex = (currentIndex + delta + count) % count
    settings.selectedConfigurationID = settings.configurations[nextIndex].id
    store.save(settings)
    refreshAll()

    isCyclingCollection = true
    defer {
        isCyclingCollection = false
    }

    apply(configuration: settings.configurations[nextIndex])
}

func apply(configuration: DesktopConfiguration) {
    do {
        try SpaceSwitcher.apply(configuration: configuration, displays: displays)
        setStatus("Applied \(configuration.name): \(desktopSummary(for: configuration)).")
    } catch {
        setStatus(error.localizedDescription, isError: true)
    }
}

}
