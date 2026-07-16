import AppKit
import Foundation

final class SwitcherTransitionController {
    private unowned let app: AppCoordinator
    private let windowFocusService = ApplicationWindowFocusService()
    private var generation = 0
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
        let activeSpacesBeforeActivation = try? app.spacesAPI.activeSpaces()

        guard app.switcherCoordinator.activationController.activateRunningSwitcherApplication(
            application,
            item: item,
            updateStatusOnFailure: true
        ) else {
            finish(token: token, succeeded: false)
            return
        }
        app.switcherCoordinator.activationController.markSwitcherItemUsed(
            item,
            applicationOverride: application
        )

        guard let configuration else {
            finish(token: token, succeeded: true)
            return
        }
        let targets = displayTargets(for: configuration)
        desktopCollectionsDebugLog(
            "begin one-shot app transition app=\(item.name) collection=\(configuration.name) displays=\(targets.count)",
            category: "SwitcherTransition"
        )
        waitForInitialActivation(
            application,
            item: item,
            configuration: configuration,
            targets: targets,
            activeSpacesBeforeActivation: activeSpacesBeforeActivation,
            previousActiveSpaces: nil,
            stableSamples: 0,
            token: token,
            settleNotBefore: Date().addingTimeInterval(spaceSettleDelay),
            deadline: Date().addingTimeInterval(activationTimeout)
        )
    }

    private var activationTimeout: TimeInterval {
        max(0.7, app.spacesAPI.missionControlWaitTime * 3)
    }

    private var switchTimeout: TimeInterval {
        max(0.8, app.spacesAPI.missionControlWaitTime * 3)
    }

    private var spaceSettleDelay: TimeInterval {
        max(0.12, app.spacesAPI.missionControlWaitTime)
    }

    private var postFocusVerificationDelay: TimeInterval {
        max(0.08, app.spacesAPI.missionControlWaitTime / 2)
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
            app.collectionsController.refreshAll()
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

    private func waitForInitialActivation(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        activeSpacesBeforeActivation: [String: SpaceID]?,
        previousActiveSpaces: [String: SpaceID]?,
        stableSamples: Int,
        token: Int,
        settleNotBefore: Date,
        deadline: Date
    ) {
        guard token == generation else {
            return
        }

        let activeSpaces = try? app.spacesAPI.activeSpaces()
        let nextStableSamples = activeSpaces != nil && activeSpaces == previousActiveSpaces
            ? stableSamples + 1
            : 0
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier ==
            application.processIdentifier
        let settled = isFrontmost && nextStableSamples >= 2 && Date() >= settleNotBefore
        if settled || Date() >= deadline {
            createAndExecutePlan(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                activeSpacesBeforeActivation: activeSpacesBeforeActivation,
                activeSpacesAfterActivation: activeSpaces ?? activeSpacesBeforeActivation ?? [:],
                token: token
            )
            return
        }

        schedule { [weak self] in
            self?.waitForInitialActivation(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                activeSpacesBeforeActivation: activeSpacesBeforeActivation,
                previousActiveSpaces: activeSpaces,
                stableSamples: nextStableSamples,
                token: token,
                settleNotBefore: settleNotBefore,
                deadline: deadline
            )
        }
    }

    private func createAndExecutePlan(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        activeSpacesBeforeActivation: [String: SpaceID]?,
        activeSpacesAfterActivation: [String: SpaceID],
        token: Int
    ) {
        guard token == generation else {
            return
        }
        let focusToken = windowFocusService.capture(
            processID: application.processIdentifier,
            displays: app.displays
        )
        let windowSpaceIDs = app.switcherCoordinator.placementService.knownWindowSpaceIDs(
            for: application,
            context: app.switcherCoordinator.placementController.switcherPlacementContext()
        )
        let plan = SwitcherSpaceTransitionPolicy.oneShotPlan(
            targets: targets,
            activeSpacesBeforeActivation: activeSpacesBeforeActivation,
            activeSpacesAfterActivation: activeSpacesAfterActivation,
            selectedWindowSpaceIDs: windowSpaceIDs,
            focusedWindowDisplayID: focusToken.displayID
        )
        logSwitcherTransitionPlan(plan, itemName: item.name)

        let displaysToSwitch = app.displays.filter { plan.displayIDsToSwitch.contains($0.id) }
        guard !displaysToSwitch.isEmpty else {
            finishTransition(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                plan: plan,
                focusToken: focusToken,
                switchError: nil,
                token: token
            )
            return
        }

        let displayBatches: [[DisplayInfo]]
        do {
            displayBatches = try SpaceSwitcher.modifierSeparatedDisplayBatches(
                configuration: configuration,
                displays: displaysToSwitch
            )
        } catch {
            finishTransition(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                plan: plan,
                focusToken: focusToken,
                switchError: error,
                token: token
            )
            return
        }

        applyNextDisplayBatch(
            application,
            item: item,
            configuration: configuration,
            targets: targets,
            plan: plan,
            focusToken: focusToken,
            remainingBatches: displayBatches,
            token: token
        )
    }

    private func applyNextDisplayBatch(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        plan: SwitcherSpaceTransitionPlan,
        focusToken: ApplicationWindowFocusService.FocusToken,
        remainingBatches: [[DisplayInfo]],
        token: Int
    ) {
        guard token == generation else {
            return
        }
        guard let displayBatch = remainingBatches.first else {
            finishTransition(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                plan: plan,
                focusToken: focusToken,
                switchError: nil,
                token: token
            )
            return
        }

        do {
            try SpaceSwitcher.apply(configuration: configuration, displays: displayBatch)
        } catch {
            finishTransition(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                plan: plan,
                focusToken: focusToken,
                switchError: error,
                token: token
            )
            return
        }

        let batchDisplayIDs = Set(displayBatch.map(\.id))
        desktopCollectionsDebugLog(
            "one-shot batch app=\(item.name) displays=\(switcherTransitionDisplayList(batchDisplayIDs))",
            category: "SwitcherTransition"
        )
        waitForOneShotSwitch(
            application,
            item: item,
            configuration: configuration,
            targets: targets,
            plan: plan,
            focusToken: focusToken,
            batchDisplayIDs: batchDisplayIDs,
            remainingBatches: Array(remainingBatches.dropFirst()),
            token: token,
            settleNotBefore: Date().addingTimeInterval(spaceSettleDelay),
            deadline: Date().addingTimeInterval(switchTimeout)
        )
    }

    private func waitForOneShotSwitch(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        plan: SwitcherSpaceTransitionPlan,
        focusToken: ApplicationWindowFocusService.FocusToken,
        batchDisplayIDs: Set<String>,
        remainingBatches: [[DisplayInfo]],
        token: Int,
        settleNotBefore: Date,
        deadline: Date
    ) {
        guard token == generation else {
            return
        }
        let outstanding = mismatchedDisplayIDs(targets: targets)
            .intersection(batchDisplayIDs)
        if (outstanding.isEmpty && Date() >= settleNotBefore) || Date() >= deadline {
            if !outstanding.isEmpty {
                desktopCollectionsDebugLog(
                    "one-shot batch timed out app=\(item.name) displays=\(switcherTransitionDisplayList(outstanding))",
                    category: "SwitcherTransition"
                )
            }
            applyNextDisplayBatch(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                plan: plan,
                focusToken: focusToken,
                remainingBatches: remainingBatches,
                token: token
            )
            return
        }

        schedule { [weak self] in
            self?.waitForOneShotSwitch(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                plan: plan,
                focusToken: focusToken,
                batchDisplayIDs: batchDisplayIDs,
                remainingBatches: remainingBatches,
                token: token,
                settleNotBefore: settleNotBefore,
                deadline: deadline
            )
        }
    }

    private func finishTransition(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        plan: SwitcherSpaceTransitionPlan,
        focusToken: ApplicationWindowFocusService.FocusToken,
        switchError: Error?,
        token: Int
    ) {
        guard token == generation else {
            return
        }
        _ = windowFocusService.restore(focusToken)
        DispatchQueue.main.asyncAfter(deadline: .now() + postFocusVerificationDelay) { [weak self] in
            self?.verifyTransition(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                plan: plan,
                switchError: switchError,
                token: token
            )
        }
    }

    private func verifyTransition(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        plan: SwitcherSpaceTransitionPlan,
        switchError: Error?,
        token: Int
    ) {
        guard token == generation else {
            return
        }
        if let switchError {
            app.setStatus(switchError.localizedDescription, isError: true)
            finish(token: token, succeeded: false)
            return
        }

        let mismatch = mismatchedDisplayIDs(targets: targets)
        let unexpectedMismatch = mismatch.subtracting(plan.selectedWindowDisplayIDs)
        if !unexpectedMismatch.isEmpty {
            app.setStatus(
                "Focused \(item.name), but displays \(switcherTransitionDisplayList(unexpectedMismatch)) did not reach \(configuration.name). No retry was made.",
                isError: true
            )
            finish(token: token, succeeded: false)
            return
        }
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier ==
            application.processIdentifier
        guard isFrontmost else {
            app.setStatus("Applied \(configuration.name), but could not focus \(item.name).", isError: true)
            finish(token: token, succeeded: false)
            return
        }

        if plan.selectedWindowDisplayIDs.isEmpty {
            app.setStatus("Applied \(configuration.name) and focused \(item.name).")
        } else {
            app.setStatus(
                "Focused \(item.name) and applied \(configuration.name) to the other displays. Move its window manually."
            )
        }
        finish(token: token, succeeded: true)
    }

    private func finish(token: Int, succeeded: Bool) {
        guard let completion = completions.removeValue(forKey: token) else {
            return
        }
        completion(succeeded)
    }

    private func mismatchedDisplayIDs(targets: [SwitcherDisplaySpaceTarget]) -> Set<String> {
        guard let activeSpaces = try? app.spacesAPI.activeSpaces() else {
            return Set(targets.map(\.displayID))
        }
        return SwitcherSpaceTransitionPolicy.mismatchedDisplayIDs(
            targets: targets,
            activeSpaces: activeSpaces
        )
    }

    private func schedule(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval, execute: action)
    }
}
