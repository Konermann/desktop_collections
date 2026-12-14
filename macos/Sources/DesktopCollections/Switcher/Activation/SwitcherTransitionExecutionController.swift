import AppKit
import Foundation

extension SwitcherTransitionController {
    func beginCollectionFirstTransition(_ context: TransitionContext) {
        let activeSpaces = try? app.spacesAPI.activeSpaces()
        let plan = SwitcherSpaceTransitionPolicy.collectionFirstPlan(
            targets: context.targets,
            activeSpaces: activeSpaces
        )
        desktopCollectionsDebugLog(
            "begin collection-first app transition app=\(context.item.name) collection=\(context.configuration.name) displays=\(context.targets.count)",
            category: "SwitcherTransition"
        )
        logSwitcherTransitionPlan(plan, itemName: context.item.name)

        executeDisplayPlan(context, plan: plan) { [weak self] switchError in
            self?.finishCollectionFirstTransition(
                context,
                plan: plan,
                switchError: switchError
            )
        }
    }

    func beginActivateThenRepairTransition(_ context: TransitionContext) {
        let activeSpacesBeforeActivation = try? app.spacesAPI.activeSpaces()
        guard activateAndRecordApplication(context.application, item: context.item) else {
            finish(token: context.token, succeeded: false)
            return
        }

        let hasFullscreenTargets = !context.targetFullscreenSpaceIDByDisplayID.isEmpty
        let deadlineOffset = hasFullscreenTargets
            ? max(1.8, activationTimeout * 2)
            : activationTimeout
        desktopCollectionsDebugLog(
            "begin one-shot app transition app=\(context.item.name) collection=\(context.configuration.name) displays=\(context.targets.count) targetFullscreen=\(context.targetFullscreenSpaceIDByDisplayID.values.sorted())",
            category: "SwitcherTransition"
        )
        waitForInitialActivation(
            context,
            activeSpacesBeforeActivation: activeSpacesBeforeActivation,
            previousActiveSpaces: nil,
            stableSamples: 0,
            hasEscalatedFullscreenGoto: false,
            escalateFullscreenAfter: Date().addingTimeInterval(0.6),
            settleNotBefore: Date().addingTimeInterval(spaceSettleDelay),
            deadline: Date().addingTimeInterval(deadlineOffset)
        )
    }

    private func waitForInitialActivation(
        _ context: TransitionContext,
        activeSpacesBeforeActivation: [String: SpaceID]?,
        previousActiveSpaces: [String: SpaceID]?,
        stableSamples: Int,
        hasEscalatedFullscreenGoto: Bool,
        escalateFullscreenAfter: Date,
        settleNotBefore: Date,
        deadline: Date
    ) {
        guard context.token == generation else {
            return
        }

        let activeSpaces = try? app.spacesAPI.activeSpaces()
        let nextStableSamples = activeSpaces != nil && activeSpaces == previousActiveSpaces
            ? stableSamples + 1
            : 0
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier ==
            context.application.processIdentifier
        let pendingFullscreen = unreachedTargetFullscreenSpaces(
            context,
            activeSpaces: activeSpaces
        )
        var nextHasEscalated = hasEscalatedFullscreenGoto
        if !pendingFullscreen.isEmpty,
           !hasEscalatedFullscreenGoto,
           Date() >= escalateFullscreenAfter {
            nextHasEscalated = true
            app.collectionWindowController.gotoFullscreenSpaces(pendingFullscreen)
        }
        let reachedFullscreenOrNone = pendingFullscreen.isEmpty
        let settled = isFrontmost &&
            reachedFullscreenOrNone &&
            nextStableSamples >= 2 &&
            Date() >= settleNotBefore
        if settled || Date() >= deadline {
            createAndExecutePlan(
                context,
                activeSpacesBeforeActivation: activeSpacesBeforeActivation,
                activeSpacesAfterActivation: activeSpaces ?? activeSpacesBeforeActivation ?? [:]
            )
            return
        }

        schedule { [weak self] in
            self?.waitForInitialActivation(
                context,
                activeSpacesBeforeActivation: activeSpacesBeforeActivation,
                previousActiveSpaces: activeSpaces,
                stableSamples: nextStableSamples,
                hasEscalatedFullscreenGoto: nextHasEscalated,
                escalateFullscreenAfter: escalateFullscreenAfter,
                settleNotBefore: settleNotBefore,
                deadline: deadline
            )
        }
    }

    private func unreachedTargetFullscreenSpaces(
        _ context: TransitionContext,
        activeSpaces: [String: SpaceID]?
    ) -> [SpaceID] {
        guard !context.targetFullscreenSpaceIDByDisplayID.isEmpty,
              let activeSpaces else {
            return []
        }
        var pending: [SpaceID] = []
        for target in context.targets {
            guard let expectedFS = context.targetFullscreenSpaceIDByDisplayID[target.displayID],
                  let managedDisplayID = target.managedDisplayID,
                  activeSpaces[managedDisplayID] != expectedFS else {
                continue
            }
            if !pending.contains(expectedFS) {
                pending.append(expectedFS)
            }
        }
        return pending
    }

    private func createAndExecutePlan(
        _ context: TransitionContext,
        activeSpacesBeforeActivation: [String: SpaceID]?,
        activeSpacesAfterActivation: [String: SpaceID]
    ) {
        guard context.token == generation else {
            return
        }
        let focusToken = windowFocusService.capture(
            processID: context.application.processIdentifier,
            displays: app.displays
        )
        let knownWindows = app.switcherCoordinator.placementService.knownWindows(
            for: context.application,
            context: app.switcherCoordinator.placementController.switcherPlacementContext()
        )
        let focusedWindowSpaceIDs = focusToken.windowID.flatMap { windowID in
            if let liveSpaceIDs = try? app.spacesAPI.windowSpaces(windowID), !liveSpaceIDs.isEmpty {
                return Set(liveSpaceIDs)
            }
            return knownWindows.rawSpaceIDsByWindowID[windowID] ?? knownWindows.spaceIDsByWindowID[windowID]
        }
        let plan = SwitcherSpaceTransitionPolicy.oneShotPlan(
            targets: context.targets,
            activeSpacesBeforeActivation: activeSpacesBeforeActivation,
            activeSpacesAfterActivation: activeSpacesAfterActivation,
            selectedWindowSpaceIDs: knownWindows.rawSpaceIDs,
            focusedWindowDisplayID: focusToken.displayID,
            focusedWindowSpaceIDs: focusedWindowSpaceIDs,
            targetFullscreenSpaceIDByDisplayID: context.targetFullscreenSpaceIDByDisplayID
        )
        logSwitcherTransitionPlan(plan, itemName: context.item.name)

        executeDisplayPlan(context, plan: plan) { [weak self] switchError in
            self?.finishActivateThenRepairTransition(
                context,
                plan: plan,
                focusToken: focusToken,
                switchError: switchError
            )
        }
    }

    private func executeDisplayPlan(
        _ context: TransitionContext,
        plan: SwitcherSpaceTransitionPlan,
        completion: @escaping (Error?) -> Void
    ) {
        let displaysToSwitch = app.displays.filter { plan.displayIDsToSwitch.contains($0.id) }
        guard !displaysToSwitch.isEmpty else {
            completion(nil)
            return
        }

        let displayBatches: [[DisplayInfo]]
        do {
            displayBatches = try SpaceSwitcher.modifierSeparatedDisplayBatches(
                configuration: context.configuration,
                displays: displaysToSwitch
            )
        } catch {
            completion(error)
            return
        }

        applyNextDisplayBatch(
            context,
            remainingBatches: displayBatches,
            completion: completion
        )
    }

    private func applyNextDisplayBatch(
        _ context: TransitionContext,
        remainingBatches: [[DisplayInfo]],
        completion: @escaping (Error?) -> Void
    ) {
        guard context.token == generation else {
            return
        }
        guard let displayBatch = remainingBatches.first else {
            completion(nil)
            return
        }

        do {
            try SpaceSwitcher.apply(configuration: context.configuration, displays: displayBatch)
        } catch {
            completion(error)
            return
        }

        let batchDisplayIDs = Set(displayBatch.map(\.id))
        desktopCollectionsDebugLog(
            "one-shot batch app=\(context.item.name) displays=\(switcherTransitionDisplayList(batchDisplayIDs))",
            category: "SwitcherTransition"
        )
        waitForOneShotSwitch(
            context,
            batchDisplayIDs: batchDisplayIDs,
            remainingBatches: Array(remainingBatches.dropFirst()),
            settleNotBefore: Date().addingTimeInterval(spaceSettleDelay),
            deadline: Date().addingTimeInterval(switchTimeout),
            completion: completion
        )
    }

    private func waitForOneShotSwitch(
        _ context: TransitionContext,
        batchDisplayIDs: Set<String>,
        remainingBatches: [[DisplayInfo]],
        settleNotBefore: Date,
        deadline: Date,
        completion: @escaping (Error?) -> Void
    ) {
        guard context.token == generation else {
            return
        }
        let outstanding = mismatchedDisplayIDs(targets: context.targets)
            .intersection(batchDisplayIDs)
        if (outstanding.isEmpty && Date() >= settleNotBefore) || Date() >= deadline {
            if !outstanding.isEmpty {
                desktopCollectionsDebugLog(
                    "one-shot batch timed out app=\(context.item.name) displays=\(switcherTransitionDisplayList(outstanding))",
                    category: "SwitcherTransition"
                )
            }
            applyNextDisplayBatch(
                context,
                remainingBatches: remainingBatches,
                completion: completion
            )
            return
        }

        schedule { [weak self] in
            self?.waitForOneShotSwitch(
                context,
                batchDisplayIDs: batchDisplayIDs,
                remainingBatches: remainingBatches,
                settleNotBefore: settleNotBefore,
                deadline: deadline,
                completion: completion
            )
        }
    }

    private func finishCollectionFirstTransition(
        _ context: TransitionContext,
        plan: SwitcherSpaceTransitionPlan,
        switchError: Error?
    ) {
        guard context.token == generation else {
            return
        }
        let activated = app.switcherCoordinator.activationController.activateRunningSwitcherApplication(
            context.application,
            item: context.item,
            updateStatusOnFailure: false
        )
        let focusedViaAccessibility = windowFocusService.focusApplication(
            processID: context.application.processIdentifier
        )
        guard activated || focusedViaAccessibility else {
            if let switchError {
                verifyTransition(context, plan: plan, switchError: switchError)
            } else {
                app.setStatus("Could not activate \(context.item.name).", isError: true)
                finish(token: context.token, succeeded: false)
            }
            return
        }
        app.switcherCoordinator.activationController.markSwitcherItemUsed(
            context.item,
            applicationOverride: context.application
        )
        waitForPostSwitchActivation(
            context,
            plan: plan,
            switchError: switchError,
            hasRetriedFocus: false,
            verifyNotBefore: Date().addingTimeInterval(postFocusVerificationDelay),
            deadline: Date().addingTimeInterval(activationTimeout)
        )
    }

    private func waitForPostSwitchActivation(
        _ context: TransitionContext,
        plan: SwitcherSpaceTransitionPlan,
        switchError: Error?,
        hasRetriedFocus: Bool,
        verifyNotBefore: Date,
        deadline: Date
    ) {
        guard context.token == generation else {
            return
        }
        if switchError != nil {
            verifyTransition(context, plan: plan, switchError: switchError)
            return
        }
        let now = Date()
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier ==
            context.application.processIdentifier
        if (isFrontmost && now >= verifyNotBefore) || now >= deadline {
            verifyTransition(context, plan: plan, switchError: nil)
            return
        }

        var nextHasRetriedFocus = hasRetriedFocus
        var nextVerifyNotBefore = verifyNotBefore
        if !isFrontmost && !hasRetriedFocus && now >= verifyNotBefore {
            nextHasRetriedFocus = true
            _ = windowFocusService.focusApplication(processID: context.application.processIdentifier)
            nextVerifyNotBefore = now.addingTimeInterval(postFocusVerificationDelay)
        }

        schedule { [weak self] in
            self?.waitForPostSwitchActivation(
                context,
                plan: plan,
                switchError: nil,
                hasRetriedFocus: nextHasRetriedFocus,
                verifyNotBefore: nextVerifyNotBefore,
                deadline: deadline
            )
        }
    }

    private func finishActivateThenRepairTransition(
        _ context: TransitionContext,
        plan: SwitcherSpaceTransitionPlan,
        focusToken: ApplicationWindowFocusService.FocusToken,
        switchError: Error?
    ) {
        guard context.token == generation else {
            return
        }
        let restored = windowFocusService.restore(focusToken)
        if !restored && plan.selectedWindowDisplayIDs.isEmpty {
            _ = windowFocusService.focusApplication(processID: context.application.processIdentifier)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + postFocusVerificationDelay) { [weak self] in
            self?.verifyTransition(context, plan: plan, switchError: switchError)
        }
    }
}
