import AppKit
import Foundation

struct SwitcherPlacementSnapshot {
    var id: UUID
    var capturedAt: Date
    var knownWindowsByProcessID: [pid_t: SwitcherKnownWindows]
    var spaceIDsByItemKey: [String: Set<SpaceID>]
    var openWindowSpaceIDsByItemKey: [String: Set<SpaceID>]
    var openWindowItemKeys: Set<String>
    var targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>]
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
    private var scheduledRefresh: DispatchWorkItem?
    private var refreshTimer: Timer?
    private var generation = 0
    private var isRefreshInFlight = false
    private var refreshRequestedWhileBusy = false

    init(app: AppCoordinator) {
        self.app = app
    }

    func start() {
        guard refreshTimer == nil else {
            return
        }

        let timer = Timer(timeInterval: 8, repeats: true) { [weak self] _ in
            guard let self,
                  self.app.switcherCoordinator.renderer.panel?.isVisible != true else {
                return
            }
            self.scheduleRefresh(after: 0)
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
        scheduleRefresh(after: 0.8)
    }

    func stop() {
        scheduledRefresh?.cancel()
        scheduledRefresh = nil
        refreshTimer?.invalidate()
        refreshTimer = nil
        generation += 1
        cachedSnapshot = nil
        installedSnapshotID = nil
    }

    func invalidate() {
        generation += 1
        cachedSnapshot = nil
        installedSnapshotID = nil
        if app.isConsentedRuntimeActive {
            scheduleRefresh(after: 0.4)
        }
    }

    @discardableResult
    func applyCachedSnapshotIfAvailable(refreshSelection: Bool) -> Bool {
        guard let snapshot = cachedSnapshot,
              Date().timeIntervalSince(snapshot.capturedAt) <= 12 else {
            return false
        }

        installKnownWindows(from: snapshot)
        app.switcherCoordinator.unexpectedAppsController.apply(
            snapshot,
            refreshSelection: refreshSelection
        )
        return true
    }

    func refreshForVisibleSwitcher() {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }

        if applyCachedSnapshotIfAvailable(refreshSelection: true) {
            app.switcherCoordinator.placementController.finishVisiblePlacementRefresh()
        }
        scheduleRefresh(after: 0)
    }

    func scheduleRefresh(after delay: TimeInterval = 0.65) {
        guard app.isConsentedRuntimeActive else {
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

        cachedSnapshot = snapshot
        installKnownWindows(from: snapshot)
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.unexpectedAppsController.apply(snapshot, refreshSelection: true)
            app.switcherCoordinator.placementController.finishVisiblePlacementRefresh()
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
        var knownWindowsByProcessID: [pid_t: SwitcherKnownWindows] = [:]
        var openWindowsByProcessID: [pid_t: ApplicationWindowFocusService.OpenNormalWindows] = [:]
        var spaceIDsByItemKey: [String: Set<SpaceID>] = [:]
        var openWindowSpaceIDsByItemKey: [String: Set<SpaceID>] = [:]
        var openWindowItemKeys = Set<String>()

        for candidate in candidates {
            let processID = candidate.processID
            let knownWindows = knownWindowsByProcessID[processID] ??
                placementService.knownWindows(processID: processID, context: context)
            knownWindowsByProcessID[processID] = knownWindows
            spaceIDsByItemKey[candidate.key] = knownWindows.spaceIDs

            let openWindows: ApplicationWindowFocusService.OpenNormalWindows?
            if let cached = openWindowsByProcessID[processID] {
                openWindows = cached
            } else {
                let discovered = windowStateService.openNormalWindows(processID: processID)
                openWindowsByProcessID[processID] = discovered
                openWindows = discovered
            }
            if openWindows?.hasAny == true {
                openWindowItemKeys.insert(candidate.key)
            }

            let openManagedWindowIDs = knownWindows.ids.intersection(openWindows?.ids ?? [])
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
