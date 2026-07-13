import AppKit
import Foundation

final class SwitcherTransitionController {
    private unowned let app: AppCoordinator
    private var generation = 0
    private var activeSpacesBeforeActivation: [String: SpaceID]?
    private var preservedDisplayIDs = Set<String>()
    private let pollInterval: TimeInterval = 0.04
    private let maxRepairAttempts = 2
    private let maxFocusRepairRounds = 1

    init(app: AppCoordinator) {
        self.app = app
    }

    func cancel() {
        generation &+= 1
        activeSpacesBeforeActivation = nil
        preservedDisplayIDs.removeAll()
    }

    func activateExistingApplication(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        collectionIndex: Int
    ) {
        cancel()
        let token = generation
        let configuration = switcherConfiguration(at: collectionIndex)
        if let configuration {
            selectConfiguration(configuration)
        }
        activeSpacesBeforeActivation = try? app.spacesAPI.activeSpaces()

        guard app.switcherCoordinator.activationController.activateRunningSwitcherApplication(
            application,
            item: item,
            updateStatusOnFailure: true
        ) else {
            return
        }
        app.switcherCoordinator.activationController.markSwitcherItemUsed(item)

        guard let configuration else {
            waitForFrontmostApplication(
                application,
                item: item,
                configuration: nil,
                targets: [],
                token: token,
                focusRepairRound: 0,
                didRetryFocus: false,
                deadline: Date().addingTimeInterval(focusTimeout)
            )
            return
        }

        let targets = displayTargets(for: configuration)
        spacesetsDebugLog(
            "begin verified app transition app=\(item.name) collection=\(configuration.name) displays=\(targets.count)",
            category: "SwitcherTransition"
        )
        waitForInitialActivation(
            application,
            item: item,
            configuration: configuration,
            targets: targets,
            token: token,
            previousActiveSpaces: nil,
            stableSamples: 0,
            deadline: Date().addingTimeInterval(activationTimeout)
        )
    }

    private var activationTimeout: TimeInterval {
        max(0.7, app.spacesAPI.missionControlWaitTime * 3)
    }

    private var repairTimeout: TimeInterval {
        max(0.8, app.spacesAPI.missionControlWaitTime * 3)
    }

    private var focusTimeout: TimeInterval {
        max(0.4, app.spacesAPI.missionControlWaitTime * 2)
    }

    private var postFocusVerificationDelay: TimeInterval {
        max(0.12, app.spacesAPI.missionControlWaitTime)
    }

    private var spaceSettleDelay: TimeInterval {
        max(0.12, app.spacesAPI.missionControlWaitTime)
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
        token: Int,
        previousActiveSpaces: [String: SpaceID]?,
        stableSamples: Int,
        deadline: Date
    ) {
        guard token == generation else {
            return
        }

        let activeSpaces = try? app.spacesAPI.activeSpaces()
        let nextStableSamples = activeSpaces == previousActiveSpaces ? stableSamples + 1 : 0
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier ==
            application.processIdentifier
        if Date() >= deadline || (isFrontmost && nextStableSamples >= 1) {
            preserveDisplaysShowingSelectedWindow(
                application,
                targets: targets,
                activeSpacesAfterActivation: activeSpaces
            )
            repairDisplaysIfNeeded(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                repairAttempt: 0,
                focusRepairRound: 0
            )
            return
        }

        schedule { [weak self] in
            self?.waitForInitialActivation(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                previousActiveSpaces: activeSpaces,
                stableSamples: nextStableSamples,
                deadline: deadline
            )
        }
    }

    private func repairDisplaysIfNeeded(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        token: Int,
        repairAttempt: Int,
        focusRepairRound: Int
    ) {
        guard token == generation else {
            return
        }

        let mismatch = mismatchedDisplayIDs(targets: targets)
        guard !mismatch.isEmpty else {
            requestFinalFocus(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                focusRepairRound: focusRepairRound
            )
            return
        }

        guard repairAttempt < maxRepairAttempts else {
            spacesetsDebugLog(
                "display repair exhausted app=\(item.name) collection=\(configuration.name) displays=\(mismatch.sorted().joined(separator: ","))",
                category: "SwitcherTransition"
            )
            requestFinalFocus(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                focusRepairRound: focusRepairRound
            )
            return
        }

        let displays = app.displays.filter { mismatch.contains($0.id) }
        do {
            try SpaceSwitcher.apply(configuration: configuration, displays: displays)
            spacesetsDebugLog(
                "repair collection displays attempt=\(repairAttempt + 1) app=\(item.name) collection=\(configuration.name) displays=\(mismatch.sorted().joined(separator: ","))",
                category: "SwitcherTransition"
            )
        } catch {
            app.setStatus(error.localizedDescription, isError: true)
            requestFinalFocus(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                focusRepairRound: focusRepairRound
            )
            return
        }

        waitForDisplayRepair(
            application,
            item: item,
            configuration: configuration,
            targets: targets,
            token: token,
            repairAttempt: repairAttempt,
            focusRepairRound: focusRepairRound,
            settleNotBefore: Date().addingTimeInterval(spaceSettleDelay),
            deadline: Date().addingTimeInterval(repairTimeout)
        )
    }

    private func waitForDisplayRepair(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        token: Int,
        repairAttempt: Int,
        focusRepairRound: Int,
        settleNotBefore: Date,
        deadline: Date
    ) {
        guard token == generation else {
            return
        }

        if mismatchedDisplayIDs(targets: targets).isEmpty,
           Date() >= settleNotBefore {
            requestFinalFocus(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                focusRepairRound: focusRepairRound
            )
            return
        }
        guard Date() < deadline else {
            repairDisplaysIfNeeded(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                repairAttempt: repairAttempt + 1,
                focusRepairRound: focusRepairRound
            )
            return
        }

        schedule { [weak self] in
            self?.waitForDisplayRepair(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                repairAttempt: repairAttempt,
                focusRepairRound: focusRepairRound,
                settleNotBefore: settleNotBefore,
                deadline: deadline
            )
        }
    }

    private func requestFinalFocus(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        token: Int,
        focusRepairRound: Int
    ) {
        guard token == generation else {
            return
        }
        if application.isHidden {
            _ = application.unhide()
        }
        _ = application.activate(options: [])
        waitForFrontmostApplication(
            application,
            item: item,
            configuration: configuration,
            targets: targets,
            token: token,
            focusRepairRound: focusRepairRound,
            didRetryFocus: false,
            deadline: Date().addingTimeInterval(focusTimeout)
        )
    }

    private func waitForFrontmostApplication(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration?,
        targets: [SwitcherDisplaySpaceTarget],
        token: Int,
        focusRepairRound: Int,
        didRetryFocus: Bool,
        deadline: Date
    ) {
        guard token == generation else {
            return
        }

        if NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier {
            guard let configuration else {
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + postFocusVerificationDelay) { [weak self] in
                self?.verifyAfterFinalFocus(
                    application,
                    item: item,
                    configuration: configuration,
                    targets: targets,
                    token: token,
                    focusRepairRound: focusRepairRound
                )
            }
            return
        }

        if Date() >= deadline {
            guard !didRetryFocus else {
                app.setStatus("Applied \(configuration?.name ?? "the current collection"), but could not focus \(item.name).", isError: true)
                return
            }
            _ = application.activate(options: [])
            waitForFrontmostApplication(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                focusRepairRound: focusRepairRound,
                didRetryFocus: true,
                deadline: Date().addingTimeInterval(focusTimeout)
            )
            return
        }

        schedule { [weak self] in
            self?.waitForFrontmostApplication(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                focusRepairRound: focusRepairRound,
                didRetryFocus: didRetryFocus,
                deadline: deadline
            )
        }
    }

    private func verifyAfterFinalFocus(
        _ application: NSRunningApplication,
        item: SwitcherItem,
        configuration: DesktopConfiguration,
        targets: [SwitcherDisplaySpaceTarget],
        token: Int,
        focusRepairRound: Int
    ) {
        guard token == generation else {
            return
        }
        let mismatch = mismatchedDisplayIDs(targets: targets)
        if !mismatch.isEmpty && focusRepairRound < maxFocusRepairRounds {
            spacesetsDebugLog(
                "final focus changed collection spaces app=\(item.name) displays=\(mismatch.sorted().joined(separator: ",")); repairing",
                category: "SwitcherTransition"
            )
            repairDisplaysIfNeeded(
                application,
                item: item,
                configuration: configuration,
                targets: targets,
                token: token,
                repairAttempt: 0,
                focusRepairRound: focusRepairRound + 1
            )
            return
        }

        if mismatch.isEmpty {
            if preservedDisplayIDs.isEmpty {
                app.setStatus("Applied \(configuration.name) and focused \(item.name).")
            } else {
                app.setStatus(
                    "Focused \(item.name) and applied \(configuration.name) to the other displays. Move its window manually."
                )
            }
        } else {
            app.setStatus(
                "Focused \(item.name), but displays \(mismatch.sorted().joined(separator: ", ")) did not settle on \(configuration.name).",
                isError: true
            )
        }
    }

    private func mismatchedDisplayIDs(
        targets: [SwitcherDisplaySpaceTarget]
    ) -> Set<String> {
        guard let activeSpaces = try? app.spacesAPI.activeSpaces() else {
            return Set(targets.map(\.displayID))
        }
        return SwitcherSpaceTransitionPolicy.mismatchedDisplayIDs(
            targets: targets,
            activeSpaces: activeSpaces,
            excluding: preservedDisplayIDs
        )
    }

    private func preserveDisplaysShowingSelectedWindow(
        _ application: NSRunningApplication,
        targets: [SwitcherDisplaySpaceTarget],
        activeSpacesAfterActivation: [String: SpaceID]?
    ) {
        guard let activeSpacesAfterActivation else {
            return
        }
        let windowSpaceIDs = app.switcherCoordinator.placementService.knownWindowSpaceIDs(
            for: application,
            context: app.switcherCoordinator.placementController.switcherPlacementContext()
        )
        preservedDisplayIDs = SwitcherSpaceTransitionPolicy.displayIDsShowingSelectedWindowOnWrongSpace(
            targets: targets,
            activeSpacesBeforeActivation: activeSpacesBeforeActivation,
            activeSpacesAfterActivation: activeSpacesAfterActivation,
            selectedWindowSpaceIDs: windowSpaceIDs
        )
        guard !preservedDisplayIDs.isEmpty else {
            return
        }
        spacesetsDebugLog(
            "preserving selected-window displays=\(preservedDisplayIDs.sorted().joined(separator: ","))",
            category: "SwitcherTransition"
        )
    }

    private func schedule(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval, execute: action)
    }
}
