import AppKit
import Foundation

extension AppCoordinator {
@objc func addConfiguration(_ sender: Any?) {
    commitEditing()
    saveFieldsIntoSelectedConfiguration()

    _ = settingsService.addConfiguration(
        displays: displays,
        selectedConfiguration: selectedConfiguration
    )
    saveSettings()
    refreshDesktopSpaceCache()
    refreshAll()
}

@objc func removeConfiguration(_ sender: Any?) {
    commitEditing()
    guard let index = selectedConfigurationIndex else {
        setStatus("Select a collection first.", isError: true)
        return
    }

    do {
        try settingsService.removeConfiguration(at: index)
    } catch SettingsMutationError.cannotRemoveLastCollection {
        setStatus("Keep at least one collection.")
        return
    } catch {
        setStatus("Select a collection first.", isError: true)
        return
    }

    saveSettings()
    refreshDesktopSpaceCache()
    refreshAll()
}

@objc func refreshDisplays(_ sender: Any?) {
    commitEditing()
    saveFieldsIntoSelectedConfiguration()
    reloadDisplays()
    settingsService.addMissingDisplayAssignments(displays: displays)
    saveSettings()
    refreshDesktopSpaceCache()
    refreshAll()
    setStatus("Displays refreshed.")
}

@objc func resetCollectionDesktopNumbers(_ sender: Any?) {
    commitEditing()
    reloadDisplays()

    let collectionCount = settingsService.resetDesktopAssignments(displays: displays)

    saveSettings()
    refreshDesktopSpaceCache()
    refreshAll()
    setStatus("Reset desktop numbers for \(collectionCount) collections.")
}

@objc func saveConfiguration(_ sender: Any?) {
    commitEditing()
    saveFieldsIntoSelectedConfiguration()
    saveSettings()
    reloadCollectionTable()
    setStatus("Saved.")
}

@objc func applyConfiguration(_ sender: Any?) {
    commitEditing()
    saveFieldsIntoSelectedConfiguration()
    saveSettings()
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
    saveSettings()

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

    let currentIndex = selectedConfigurationIndex ?? 0
    let configuration: DesktopConfiguration
    do {
        configuration = try settingsService.cycleConfiguration(from: currentIndex, delta: delta)
    } catch {
        setStatus("Create a collection first.", isError: true)
        return
    }
    saveSettings()
    refreshAll()

    isCyclingCollection = true
    defer {
        isCyclingCollection = false
    }

    apply(configuration: configuration)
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
