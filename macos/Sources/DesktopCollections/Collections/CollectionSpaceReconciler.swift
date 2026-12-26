import AppKit
import CoreGraphics
import Foundation

final class CollectionSpaceReconciler {
    private struct DisplayTarget {
        let displayID: CGDirectDisplayID
        let label: String
    }

    private struct Summary {
        var added = 0
        var removed = 0
        var failures: [String] = []
    }

    private unowned let app: AppCoordinator
    private let queue = DispatchQueue(label: "io.github.konermann.desktopcollections.collection-space-reconciler")
    private var isReconciling = false
    private var waitingRequest: (preferredRemovalIndex: Int?, resetAssignmentsOnSuccess: Bool)?

    init(app: AppCoordinator) {
        self.app = app
    }

    func reconcileAfterCollectionChange(preferredRemovalIndex: Int? = nil) {
        guard app.settings.automaticallyManageSpacesForCollections == true else {
            return
        }

        startReconciliation(
            preferredRemovalIndex: preferredRemovalIndex,
            resetAssignmentsOnSuccess: false
        )
    }

    func equalizeCurrentDisplayLayout() {
        guard app.spacesAPI.screensHaveSeparateSpaces() else {
            app.setStatus(
                "Equalizing each display requires 'Displays have separate Spaces' in macOS System Settings.",
                isError: true
            )
            return
        }

        startReconciliation(
            preferredRemovalIndex: nil,
            resetAssignmentsOnSuccess: true
        )
    }

    private func startReconciliation(
        preferredRemovalIndex: Int?,
        resetAssignmentsOnSuccess: Bool
    ) {
        guard !isReconciling else {
            waitingRequest = (
                preferredRemovalIndex,
                resetAssignmentsOnSuccess || waitingRequest?.resetAssignmentsOnSuccess == true
            )
            return
        }

        let targetCount = max(app.settings.configurations.count, 1)
        let targets = displayTargets()
        guard !targets.isEmpty else {
            app.setStatus("Collection updated, but no displays were available for Space matching.", isError: true)
            return
        }

        isReconciling = true
        app.setStatus("Equalizing native Spaces across \(targets.count) display(s)...")
        queue.async { [weak self] in
            guard let self else {
                return
            }
            let summary = self.reconcile(
                targets: targets,
                targetCount: targetCount,
                preferredRemovalIndex: preferredRemovalIndex
            )
            DispatchQueue.main.async { [weak self] in
                self?.finish(
                    summary: summary,
                    targetCount: targetCount,
                    displayCount: targets.count,
                    resetAssignmentsOnSuccess: resetAssignmentsOnSuccess
                )
            }
        }
    }

    private func displayTargets() -> [DisplayTarget] {
        let screens = app.spacesAPI.screensHaveSeparateSpaces()
            ? NSScreen.screens
            : [NSScreen.main].compactMap { $0 }

        return screens.enumerated().compactMap { fallbackIndex, screen in
            guard let displayID = SpaceService.screenCGDisplayID(screen) else {
                return nil
            }
            let storedDisplayID = String(displayID)
            let displayIndex = app.displays.firstIndex { $0.id == storedDisplayID } ?? fallbackIndex
            return DisplayTarget(
                displayID: displayID,
                label: app.workspaceNaming.monitorLabel(forDisplayAt: displayIndex)
            )
        }
    }

    private func reconcile(
        targets: [DisplayTarget],
        targetCount: Int,
        preferredRemovalIndex: Int?
    ) -> Summary {
        var summary = Summary()
        var usedMissionControl = false
        defer {
            if usedMissionControl {
                try? app.spacesAPI.closeMissionControl()
            }
        }

        for target in targets {
            do {
                var userSpaceIDs = try currentUserSpaceIDs(displayID: target.displayID)
                let activeSpaceID = try app.spacesAPI.activeSpaceOnScreen(.displayID(target.displayID))
                let plan = CollectionSpaceReconciliationPlan.make(
                    userSpaceIDs: userSpaceIDs,
                    activeSpaceID: activeSpaceID,
                    targetCount: targetCount,
                    preferredRemovalIndex: preferredRemovalIndex
                )

                for _ in 0..<plan.additionsNeeded {
                    usedMissionControl = true
                    try app.spacesAPI.addSpaceToScreen(.displayID(target.displayID), closeMissionControl: false)
                    userSpaceIDs = try waitForUserSpaceCount(
                        displayID: target.displayID,
                        expectedCount: userSpaceIDs.count + 1
                    )
                    summary.added += 1
                }

                for spaceID in plan.removalSpaceIDs {
                    usedMissionControl = true
                    try app.spacesAPI.removeSpace(spaceID, closeMissionControl: false)
                    userSpaceIDs = try waitForUserSpaceCount(
                        displayID: target.displayID,
                        expectedCount: userSpaceIDs.count - 1
                    )
                    summary.removed += 1
                }
            } catch {
                summary.failures.append("\(target.label): \(error.localizedDescription)")
            }
        }

        return summary
    }

    private func currentUserSpaceIDs(displayID: CGDirectDisplayID) throws -> [SpaceID] {
        try app.spacesAPI.spacesForScreen(.displayID(displayID)).filter {
            try app.spacesAPI.spaceType($0) == .user
        }
    }

    private func waitForUserSpaceCount(
        displayID: CGDirectDisplayID,
        expectedCount: Int,
        timeout: TimeInterval = 2
    ) throws -> [SpaceID] {
        let deadline = Date().addingTimeInterval(timeout)
        var latestSpaceIDs = try currentUserSpaceIDs(displayID: displayID)
        while latestSpaceIDs.count != expectedCount && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.08)
            latestSpaceIDs = try currentUserSpaceIDs(displayID: displayID)
        }
        guard latestSpaceIDs.count == expectedCount else {
            throw DesktopCollectionsError.message(
                "Mission Control reported \(latestSpaceIDs.count) normal Spaces; expected \(expectedCount)."
            )
        }
        return latestSpaceIDs
    }

    private func finish(
        summary: Summary,
        targetCount: Int,
        displayCount: Int,
        resetAssignmentsOnSuccess: Bool
    ) {
        isReconciling = false

        if summary.failures.isEmpty && resetAssignmentsOnSuccess {
            app.collectionsController.reloadDisplays(refreshSpaceCache: false)
            app.settingsService.resetDesktopAssignments(
                displays: app.spaceService.nativeSpaceOrderedDisplays()
            )
            app.saveSettings()
            app.settingsWindowCoordinator.refreshIfVisible()
        }

        app.refreshDesktopSpaceCache()
        let result = "Added \(summary.added), removed \(summary.removed) across \(displayCount) display(s)."
        if summary.failures.isEmpty {
            let assignmentResult = resetAssignmentsOnSuccess ?
                " Desktop assignments were reset for the native Desktop order." : ""
            app.setStatus("Native Spaces matched to \(targetCount) collections.\(assignmentResult) \(result)")
        } else {
            app.setStatus(
                "Could not fully equalize native Spaces. \(result) \(summary.failures.joined(separator: " | "))",
                isError: true
            )
        }
        desktopCollectionsDebugLog(
            "target=\(targetCount) added=\(summary.added) removed=\(summary.removed) failures=\(summary.failures)",
            category: "SpaceReconciliation"
        )

        if let waitingRequest {
            self.waitingRequest = nil
            startReconciliation(
                preferredRemovalIndex: waitingRequest.preferredRemovalIndex,
                resetAssignmentsOnSuccess: waitingRequest.resetAssignmentsOnSuccess
            )
        }
    }
}
