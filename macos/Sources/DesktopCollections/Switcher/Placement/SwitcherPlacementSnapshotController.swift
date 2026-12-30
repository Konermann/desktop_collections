import AppKit
import Foundation

struct SwitcherPlacementSnapshotSignature: Equatable {
    var spaceIDsByItemKey: [String: Set<SpaceID>]
    var openWindowSpaceIDsByItemKey: [String: Set<SpaceID>]
    var openWindowItemKeys: Set<String>
    var targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>]
}

struct SwitcherPlacementSnapshot {
    var id: UUID
    var capturedAt: Date
    var knownWindowsByProcessID: [pid_t: SwitcherKnownWindows]
    var spaceIDsByItemKey: [String: Set<SpaceID>]
    var openWindowSpaceIDsByItemKey: [String: Set<SpaceID>]
    var openWindowItemKeys: Set<String>
    var targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>]

    var signature: SwitcherPlacementSnapshotSignature {
        SwitcherPlacementSnapshotSignature(
            spaceIDsByItemKey: spaceIDsByItemKey,
            openWindowSpaceIDsByItemKey: openWindowSpaceIDsByItemKey,
            openWindowItemKeys: openWindowItemKeys,
            targetSpaceIDsByConfigurationID: targetSpaceIDsByConfigurationID
        )
    }
}

final class SwitcherPlacementSnapshotController {
    private struct Candidate {
        var key: String
        var processID: pid_t
        /// Asking an app for its open windows wakes it up, so this is only done where the switcher shows them.
        var needsOpenWindows: Bool
    }

    private unowned let app: AppCoordinator
    private let workerQueue = DispatchQueue(
        label: "io.github.konermann.desktopcollections.switcher-placement",
        qos: .utility
    )
    /// The tool that draws the pictures of the settings brings its own.
    var cachedSnapshot: SwitcherPlacementSnapshot?
    private var installedSnapshotID: UUID?
    private var lastAppliedSignature: SwitcherPlacementSnapshotSignature?
    private var scheduledRefresh: DispatchWorkItem?
    private var generation = 0
    private var isRefreshInFlight = false
    private var refreshRequestedWhileBusy = false
    private var isPausedForSystemState = false

    init(app: AppCoordinator) {
        self.app = app
    }

    /// Changes of apps, desktops and displays refresh the snapshot, and so does opening the switcher.
    func start() {
        isPausedForSystemState = false
        scheduleRefresh(after: 0.8)
    }

    func pauseForSystemState() {
        isPausedForSystemState = true
        scheduledRefresh?.cancel()
        scheduledRefresh = nil
    }

    func resumeFromSystemState() {
        isPausedForSystemState = false
        scheduleRefresh(after: 0.5)
    }

    func stop() {
        scheduledRefresh?.cancel()
        scheduledRefresh = nil
        generation += 1
        cachedSnapshot = nil
        installedSnapshotID = nil
        lastAppliedSignature = nil
    }

    func invalidate() {
        generation += 1
        cachedSnapshot = nil
        installedSnapshotID = nil
        lastAppliedSignature = nil
        app.switcherCoordinator.preparation.contentDidChange()
        if app.isConsentedRuntimeActive && !isPausedForSystemState {
            scheduleRefresh(after: 0.4)
        }
    }

    /// The first picture may show what was known before, but decisions about windows need current data.
    func dropOutdatedWindows() {
        if let cachedSnapshot, Date().timeIntervalSince(cachedSnapshot.capturedAt) < 2 {
            return
        }
        installedSnapshotID = nil
        app.switcherCoordinator.placementService.invalidateCache()
    }

    @discardableResult
    func applyCachedSnapshotIfAvailable(refreshSelection: Bool) -> Bool {
        guard let snapshot = cachedSnapshot else {
            return false
        }

        installKnownWindows(from: snapshot)
        app.switcherCoordinator.unexpectedAppsController.apply(
            snapshot,
            refreshSelection: refreshSelection
        )
        lastAppliedSignature = snapshot.signature
        return true
    }

    func refreshForVisibleSwitcher() {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }

        let alreadyAppliedCurrentSnapshot = cachedSnapshot.map { $0.id == installedSnapshotID } ?? false
        if !alreadyAppliedCurrentSnapshot,
           applyCachedSnapshotIfAvailable(refreshSelection: true) {
            app.switcherCoordinator.placementController.finishVisiblePlacementRefresh()
        }
        scheduleRefresh(after: 0)
    }

    func scheduleRefresh(after delay: TimeInterval = 0.65) {
        guard app.isConsentedRuntimeActive,
              !isPausedForSystemState else {
            return
        }

        scheduledRefresh?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.beginRefresh()
        }
        scheduledRefresh = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func beginRefresh() {
        scheduledRefresh = nil
        guard !isRefreshInFlight else {
            refreshRequestedWhileBusy = true
            return
        }
        guard !app.desktopSpaceIDByDisplayID.isEmpty,
              !app.managedDisplayIDByDisplayID.isEmpty else {
            // Schedules a refresh if it works. Otherwise the next change of an app, desktop or display tries again.
            app.updateDesktopSpaceMap()
            return
        }

        app.switcherCoordinator.discoveryController.runningApplications.checkInBackground()
        let model = DesktopCollectionsProfiler.measure("Switcher.prewarmModel", thresholdMs: 5) {
            app.switcherCoordinator.discoveryController.availableSwitcherCollectionModel()
        }
        app.switcherCoordinator.discoveryController.prewarmSwitcherIcons(from: model)
        let candidates = placementCandidates(for: model)
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let targetSpaceIDsByConfigurationID = Dictionary(uniqueKeysWithValues:
            model.rows
                .filter(\.isCollection)
                .map { row in
                    (
                        row.configuration.id,
                        app.switcherCoordinator.placementService.targetSpaceIDs(
                            for: row.configuration,
                            context: context
                        )
                    )
                }
        )
        let refreshGeneration = generation
        isRefreshInFlight = true

        workerQueue.async { [weak self] in
            guard let self else {
                return
            }
            let snapshot = DesktopCollectionsProfiler.measure(
                "Switcher.prewarmPlacement",
                thresholdMs: 8
            ) {
                self.makeSnapshot(
                    candidates: candidates,
                    context: context,
                    targetSpaceIDsByConfigurationID: targetSpaceIDsByConfigurationID
                )
            }
            DispatchQueue.main.async { [weak self] in
                self?.finishRefresh(snapshot, generation: refreshGeneration)
            }
        }
    }

    private func finishRefresh(_ snapshot: SwitcherPlacementSnapshot, generation refreshGeneration: Int) {
        isRefreshInFlight = false
        guard refreshGeneration == generation else {
            scheduleRequestedRefresh()
            return
        }

        let previousSignature = lastAppliedSignature
        cachedSnapshot = snapshot
        let knownWindows = snapshot.knownWindowsByProcessID.values
        if knownWindows.allSatisfy(\.isComplete) {
            app.spaceService.fullscreenSpaceStore.pruneClosedWindows(keeping: Set(knownWindows.flatMap(\.ids)))
        }
        let hasNewWindows = installKnownWindows(from: snapshot)
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            if hasNewWindows || previousSignature != snapshot.signature {
                lastAppliedSignature = snapshot.signature
                app.switcherCoordinator.unexpectedAppsController.apply(snapshot, refreshSelection: true)
                app.switcherCoordinator.placementController.finishVisiblePlacementRefresh()
            }
        } else if previousSignature != snapshot.signature || !app.switcherCoordinator.preparation.isOpeningDrawn {
            app.switcherCoordinator.preparation.drawOpening()
        }
        scheduleRequestedRefresh()
    }

    private func scheduleRequestedRefresh() {
        guard refreshRequestedWhileBusy else {
            return
        }
        refreshRequestedWhileBusy = false
        scheduleRefresh(after: 0.4)
    }

    @discardableResult
    private func installKnownWindows(from snapshot: SwitcherPlacementSnapshot) -> Bool {
        guard installedSnapshotID != snapshot.id else {
            return false
        }
        installedSnapshotID = snapshot.id
        return app.switcherCoordinator.placementService.installKnownWindowsSnapshot(
            snapshot.knownWindowsByProcessID
        )
    }

    private func placementCandidates(for model: SwitcherCollectionModel) -> [Candidate] {
        let showsOpenWindows = Set((model.everywhereItems + model.searchOnlyItems).map(\.dedupeKey))
        var seen = Set<String>()
        return model.allItems.compactMap { item in
            guard let application = item.application,
                  seen.insert(item.dedupeKey).inserted else {
                return nil
            }
            return Candidate(
                key: item.dedupeKey,
                processID: application.facts.processID,
                needsOpenWindows: showsOpenWindows.contains(item.dedupeKey)
            )
        }
    }

    private func makeSnapshot(
        candidates: [Candidate],
        context: SwitcherPlacementContext,
        targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>]
    ) -> SwitcherPlacementSnapshot {
        let placementService = SwitcherPlacementService()
        let windowStateService = ApplicationWindowFocusService()
        var uniqueProcessIDs: [pid_t] = []
        var seenProcessIDs: Set<pid_t> = []
        uniqueProcessIDs.reserveCapacity(candidates.count)
        for candidate in candidates where seenProcessIDs.insert(candidate.processID).inserted {
            uniqueProcessIDs.append(candidate.processID)
        }

        var knownWindowsByProcessID: [pid_t: SwitcherKnownWindows] = [:]
        knownWindowsByProcessID.reserveCapacity(uniqueProcessIDs.count)
        for processID in uniqueProcessIDs {
            knownWindowsByProcessID[processID] = placementService.knownWindows(
                processID: processID,
                context: context
            )
        }

        let openWindowProcessIDs = Array(Set(candidates.filter(\.needsOpenWindows).map(\.processID)))
        var openWindowsByProcessID: [pid_t: ApplicationWindowFocusService.OpenNormalWindows] = [:]
        let resultsLock = NSLock()
        DispatchQueue.concurrentPerform(iterations: openWindowProcessIDs.count) { index in
            let processID = openWindowProcessIDs[index]
            let discovered = windowStateService.openNormalWindows(processID: processID)
            resultsLock.withLock {
                openWindowsByProcessID[processID] = discovered
            }
        }

        var spaceIDsByItemKey: [String: Set<SpaceID>] = [:]
        var openWindowSpaceIDsByItemKey: [String: Set<SpaceID>] = [:]
        var openWindowItemKeys = Set<String>()
        spaceIDsByItemKey.reserveCapacity(candidates.count)
        openWindowSpaceIDsByItemKey.reserveCapacity(candidates.count)

        for candidate in candidates {
            let processID = candidate.processID
            let knownWindows = knownWindowsByProcessID[processID] ??
                SwitcherKnownWindows(ids: [], spaceIDs: [], spaceIDsByWindowID: [:], isComplete: false)
            spaceIDsByItemKey[candidate.key] = knownWindows.spaceIDs

            let openWindows = openWindowsByProcessID[processID]
            if openWindows?.hasAny == true || !knownWindows.fullscreenSpaceIDsByWindowID.isEmpty {
                openWindowItemKeys.insert(candidate.key)
            }

            let openManagedWindowIDs = knownWindows.ids
                .intersection(openWindows?.ids ?? [])
                .union(knownWindows.fullscreenSpaceIDsByWindowID.keys)
            openWindowSpaceIDsByItemKey[candidate.key] = Set(openManagedWindowIDs.flatMap { windowID in
                knownWindows.spaceIDsByWindowID[windowID] ?? []
            })
        }

        return SwitcherPlacementSnapshot(
            id: UUID(),
            capturedAt: Date(),
            knownWindowsByProcessID: knownWindowsByProcessID,
            spaceIDsByItemKey: spaceIDsByItemKey,
            openWindowSpaceIDsByItemKey: openWindowSpaceIDsByItemKey,
            openWindowItemKeys: openWindowItemKeys,
            targetSpaceIDsByConfigurationID: targetSpaceIDsByConfigurationID
        )
    }
}
