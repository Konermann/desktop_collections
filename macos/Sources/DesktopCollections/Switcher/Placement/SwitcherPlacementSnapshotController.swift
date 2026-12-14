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
    }

    private unowned let app: AppCoordinator
    private let workerQueue = DispatchQueue(
        label: "io.github.konermann.desktopcollections.switcher-placement",
        qos: .utility
    )
    private var cachedSnapshot: SwitcherPlacementSnapshot?
    private var installedSnapshotID: UUID?
    private var lastAppliedSignature: SwitcherPlacementSnapshotSignature?
    private var scheduledRefresh: DispatchWorkItem?
    private var refreshTimer: Timer?
    private var generation = 0
    private var isRefreshInFlight = false
    private var refreshRequestedWhileBusy = false
    private var isPausedForSystemState = false

    init(app: AppCoordinator) {
        self.app = app
    }

    func start() {
        isPausedForSystemState = false
        guard refreshTimer == nil else {
            return
        }

        // Event-driven refreshes handle app/space/screen changes; keep only a gentle fallback timer.
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            guard let self,
                  !self.isPausedForSystemState,
                  self.app.switcherCoordinator.renderer.panel?.isVisible != true else {
                return
            }
            self.scheduleRefresh(after: 0)
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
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
        refreshTimer?.invalidate()
        refreshTimer = nil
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
        if app.isConsentedRuntimeActive && !isPausedForSystemState {
            scheduleRefresh(after: 0.4)
        }
    }

    @discardableResult
    func applyCachedSnapshotIfAvailable(refreshSelection: Bool) -> Bool {
        guard let snapshot = cachedSnapshot,
              Date().timeIntervalSince(snapshot.capturedAt) <= 15 else {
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
            scheduleRefresh(after: 0.8)
            return
        }

        let model = DesktopCollectionsProfiler.measure("Switcher.prewarmModel", thresholdMs: 5) {
            app.switcherCoordinator.discoveryController.availableSwitcherCollectionModel()
        }
        app.switcherCoordinator.discoveryController.prewarmSwitcherIcons(from: model)
        let candidates = placementCandidates(for: model)
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let targetSpaceIDsByConfigurationID = Dictionary(uniqueKeysWithValues:
            model.rows
                .filter { !$0.isEverywhereRow }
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
        installKnownWindows(from: snapshot)
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            let needsRender = previousSignature != snapshot.signature ||
                app.switcherCoordinator.placementController.hasMissingDisplayedPlacementStatus()
            if needsRender {
                lastAppliedSignature = snapshot.signature
                app.switcherCoordinator.unexpectedAppsController.apply(snapshot, refreshSelection: true)
                app.switcherCoordinator.placementController.finishVisiblePlacementRefresh()
            }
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

    private func installKnownWindows(from snapshot: SwitcherPlacementSnapshot) {
        guard installedSnapshotID != snapshot.id else {
            return
        }
        app.switcherCoordinator.placementService.installKnownWindowsSnapshot(
            snapshot.knownWindowsByProcessID
        )
        installedSnapshotID = snapshot.id
    }

    private func placementCandidates(for model: SwitcherCollectionModel) -> [Candidate] {
        let items = model.rows.flatMap(\.items) + model.everywhereItems + model.searchOnlyItems
        var seen = Set<String>()
        return items.compactMap { item in
            guard let application = item.application,
                  seen.insert(item.dedupeKey).inserted else {
                return nil
            }
            return Candidate(key: item.dedupeKey, processID: application.processIdentifier)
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

        var openWindowsResults = Array<ApplicationWindowFocusService.OpenNormalWindows?>(
            repeating: nil,
            count: uniqueProcessIDs.count
        )
        let resultsLock = NSLock()
        DispatchQueue.concurrentPerform(iterations: uniqueProcessIDs.count) { index in
            let discovered = windowStateService.openNormalWindows(processID: uniqueProcessIDs[index])
            resultsLock.lock()
            openWindowsResults[index] = discovered
            resultsLock.unlock()
        }

        var openWindowsByProcessID: [pid_t: ApplicationWindowFocusService.OpenNormalWindows] = [:]
        openWindowsByProcessID.reserveCapacity(uniqueProcessIDs.count)
        for (index, processID) in uniqueProcessIDs.enumerated() {
            if let discovered = openWindowsResults[index] {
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
