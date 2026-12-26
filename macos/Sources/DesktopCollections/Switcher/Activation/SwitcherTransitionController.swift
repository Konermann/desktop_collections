import AppKit
import Foundation

final class SwitcherTransitionController {
    struct TransitionContext {
        let application: NSRunningApplication
        let item: SwitcherItem
        let configuration: DesktopConfiguration
        let targets: [SwitcherDisplaySpaceTarget]
        let targetFullscreenSpaceIDByDisplayID: [String: SpaceID]
        let token: Int
    }

    unowned let app: AppCoordinator
    let windowFocusService = ApplicationWindowFocusService()
    /// Changes with every new switch, so that an older one can tell that it is no longer wanted.
    private(set) var generation = 0
    private var completions: [Int: (Bool) -> Void] = [:]
    private let pollInterval: TimeInterval = 0.04

    init(app: AppCoordinator) {
        self.app = app
    }

    func cancel() {
        let pendingCompletions = Array(completions.values)
        completions.removeAll()
        generation &+= 1
        pendingCompletions.forEach { $0(false) }
    }

    func activateExistingApplication(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        collectionIndex: Int
    ) {
        activateExistingApplication(
            application,
            item: item,
            configuration: switcherConfiguration(at: collectionIndex),
            completion: nil
        )
    }

    func activateExistingApplication(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        completion: @escaping (Bool) -> Void
    ) {
        activateExistingApplication(
            application,
            item: item,
            configuration: Optional(configuration),
            completion: completion
        )
    }

    private func activateExistingApplication(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration?,
        completion: ((Bool) -> Void)?
    ) {
        cancel()
        let token = generation
        if let completion {
            completions[token] = completion
        }
        if let configuration {
            selectConfiguration(configuration)
        }
        app.switcherCoordinator.placementSnapshotController.dropOutdatedWindows()

        guard let configuration else {
            guard activateAndRecordApplication(application, item: item) else {
                finish(token: token, succeeded: false)
                return
            }
            finish(token: token, succeeded: true)
            return
        }

        let targetFullscreenByDisplay = targetFullscreenSpaceIDsByDisplay(
            for: application,
            configuration: configuration
        )
        let context = TransitionContext(
            application: application,
            item: item,
            configuration: configuration,
            targets: displayTargets(for: configuration),
            targetFullscreenSpaceIDByDisplayID: targetFullscreenByDisplay,
            token: token
        )
        let order = SwitcherSpaceTransitionPolicy.transitionOrder(
            isAssignedToAllDesktops: isAssignedToAllDesktops(item),
            isEverywhereApp: isEverywhereApp(item),
            hasTargetFullscreenSpace: !targetFullscreenByDisplay.isEmpty
        )
        switch order {
        case .switchCollectionThenActivate:
            beginCollectionFirstTransition(context)
        case .activateThenRepairDisplays:
            beginActivateThenRepairTransition(context)
        }
    }

    var activationTimeout: TimeInterval {
        max(0.7, app.spacesAPI.missionControlWaitTime * 3)
    }

    var switchTimeout: TimeInterval {
        max(0.8, app.spacesAPI.missionControlWaitTime * 3)
    }

    var spaceSettleDelay: TimeInterval {
        max(0.12, app.spacesAPI.missionControlWaitTime)
    }

    var postFocusVerificationDelay: TimeInterval {
        max(0.08, app.spacesAPI.missionControlWaitTime / 2)
    }

    func activateAndRecordApplication(
        _ application: NSRunningApplication,
        item: SwitcherItem
    ) -> Bool {
        guard app.switcherCoordinator.activationController.activateRunningSwitcherApplication(
            application,
            item: item,
            updateStatusOnFailure: true
        ) else {
            return false
        }
        app.switcherCoordinator.activationController.markSwitcherItemUsed(
            item,
            applicationOverride: application
        )
        return true
    }

    func verifyTransition(
        _ context: TransitionContext,
        plan: SwitcherSpaceTransitionPlan,
        switchError: Error?
    ) {
        guard context.token == generation else {
            return
        }
        if let switchError {
            app.setStatus(switchError.localizedDescription, isError: true)
            finish(token: context.token, succeeded: false)
            return
        }

        let mismatch = mismatchedDisplayIDs(targets: context.targets)
        let unexpectedMismatch = mismatch.subtracting(plan.selectedWindowDisplayIDs)
        if !unexpectedMismatch.isEmpty {
            app.setStatus(
                "Focused \(context.item.name), but displays \(switcherTransitionDisplayList(unexpectedMismatch)) did not reach \(context.configuration.name). No retry was made.",
                isError: true
            )
            finish(token: context.token, succeeded: false)
            return
        }
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier ==
            context.application.processIdentifier
        guard isFrontmost else {
            app.setStatus(
                "Applied \(context.configuration.name), but could not focus \(context.item.name).",
                isError: true
            )
            finish(token: context.token, succeeded: false)
            return
        }

        if plan.selectedWindowDisplayIDs.isEmpty ||
            selectedDisplaysMatchCollectionViaFullscreen(
                plan.selectedWindowDisplayIDs,
                targets: context.targets,
                targetFullscreenSpaceIDByDisplayID: context.targetFullscreenSpaceIDByDisplayID
            ) {
            app.setStatus("Applied \(context.configuration.name) and focused \(context.item.name).")
        } else {
            app.setStatus(
                "Focused \(context.item.name) and applied \(context.configuration.name) to the other displays. Move its window manually."
            )
        }
        finish(token: context.token, succeeded: true)
    }

    private func targetFullscreenSpaceIDsByDisplay(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> [String: SpaceID] {
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }
        let placementContext = app.switcherCoordinator.placementController.switcherPlacementContext()
        let knownWindows = app.switcherCoordinator.placementService.knownWindows(
            for: application,
            context: placementContext
        )
        return CollectionWindowPolicy.fullscreenTargetPlan(
            displays: app.displays,
            configuration: configuration,
            desktopSpaceIDByDisplayID: app.desktopSpaceIDByDisplayID,
            knownWindows: knownWindows
        ).fullscreenSpaceIDByDisplayID
    }

    private func selectedDisplaysMatchCollectionViaFullscreen(
        _ displayIDs: Set<String>,
        targets: [SwitcherDisplaySpaceTarget],
        targetFullscreenSpaceIDByDisplayID: [String: SpaceID]
    ) -> Bool {
        guard !displayIDs.isEmpty,
              let activeSpaces = try? app.spacesAPI.activeSpaces() else {
            return false
        }
        return displayIDs.allSatisfy { displayID in
            guard let target = targets.first(where: { $0.displayID == displayID }),
                  let managedDisplayID = target.managedDisplayID,
                  let activeSpaceID = activeSpaces[managedDisplayID] else {
                return false
            }
            if let expectedFS = targetFullscreenSpaceIDByDisplayID[displayID],
               activeSpaceID == expectedFS {
                return true
            }
            guard let expectedSpaceID = target.expectedSpaceID else {
                return false
            }
            return app.spaceService.fullscreenSpaceStore
                .originUserSpace(forFullscreenSpaceID: activeSpaceID) == expectedSpaceID
        }
    }

    func finish(token: Int, succeeded: Bool) {
        guard let completion = completions.removeValue(forKey: token) else {
            return
        }
        completion(succeeded)
    }

    func mismatchedDisplayIDs(targets: [SwitcherDisplaySpaceTarget]) -> Set<String> {
        guard let activeSpaces = try? app.spacesAPI.activeSpaces() else {
            return Set(targets.map(\.displayID))
        }
        return SwitcherSpaceTransitionPolicy.mismatchedDisplayIDs(
            targets: targets,
            activeSpaces: activeSpaces
        )
    }

    func schedule(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval, execute: action)
    }

    private func isAssignedToAllDesktops(_ item: SwitcherItem) -> Bool {
        if item.isAssignedToAllDesktops {
            return true
        }
        return matchesConfiguredEntries(app.settings.switcherAllDesktopsApps ?? [], item: item)
    }

    private func isEverywhereApp(_ item: SwitcherItem) -> Bool {
        if item.collectionRole == .everywhereMirror {
            return true
        }
        if app.switcherCoordinator.everywhereItems.contains(where: { $0.dedupeKey == item.dedupeKey }) {
            return true
        }
        let quickAccessEntries = app.settings.switcherCollectionApps?[AppCoordinator.switcherQuickAccessKey] ?? []
        return matchesConfiguredEntries(quickAccessEntries, item: item)
    }

    private func matchesConfiguredEntries(
        _ entries: [SwitcherKnownApp],
        item: SwitcherItem
    ) -> Bool {
        if entries.contains(where: { $0.id == item.id }) {
            return true
        }
        guard let launchPath = item.launchURL?.standardizedFileURL.path else {
            return false
        }
        return entries.contains { entry in
            app.switcherCoordinator.appIdentityLookupController.switcherLaunchURL(for: entry)?
                .standardizedFileURL.path == launchPath
        }
    }

    private func switcherConfiguration(at index: Int) -> DesktopConfiguration? {
        guard app.switcherCoordinator.rows.indices.contains(index) else {
            return nil
        }
        let row = app.switcherCoordinator.rows[index]
        guard !row.isEverywhereRow,
              app.settings.configurations.indices.contains(row.configurationIndex) else {
            return nil
        }
        return app.settings.configurations[row.configurationIndex]
    }

    private func selectConfiguration(_ configuration: DesktopConfiguration) {
        guard app.settings.selectedConfigurationID != configuration.id else {
            return
        }
        do {
            try app.settingsService.selectConfiguration(id: configuration.id)
            app.saveSettings()
            app.settingsWindowCoordinator.refreshIfVisible()
        } catch {
            app.setStatus("Could not select \(configuration.name).", isError: true)
        }
    }

    private func displayTargets(for configuration: DesktopConfiguration) -> [SwitcherDisplaySpaceTarget] {
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }

        return app.displays.map { display in
            let desktopNumber = configuration.assignments[display.id] ?? 1
            return SwitcherDisplaySpaceTarget(
                displayID: display.id,
                managedDisplayID: app.managedDisplayIDByDisplayID[display.id],
                expectedSpaceID: app.desktopSpaceIDByDisplayID[display.id]?[desktopNumber]
            )
        }
    }
}
