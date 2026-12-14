import AppKit
import Foundation

// Ensure AppKit is initialized for real NSFont / NSView / NSPanel layout measurements.
_ = NSApplication.shared

let args = CommandLine.arguments
var saveBaselinePath: String?
var compareBaselinePath: String?
var index = 1
while index < args.count {
    switch args[index] {
    case "--save-baseline":
        if index + 1 < args.count {
            saveBaselinePath = args[index + 1]
            index += 1
        }
    case "--compare":
        if index + 1 < args.count {
            compareBaselinePath = args[index + 1]
            index += 1
        }
    default:
        break
    }
    index += 1
}

let fixture = BenchmarkFixture.make()
let tempDir = FileManager.default.temporaryDirectory
    .appendingPathComponent("DesktopCollectionsBench-\(UUID().uuidString)", isDirectory: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

let usageLedger = UsageStatisticsLedger(
    store: UsageStatisticsStore(url: tempDir.appendingPathComponent("usage.json")),
    saveDelay: 60
)
for (idx, item) in fixture.runningItems.enumerated() {
    usageLedger.recordUsage(
        for: item.id,
        displayName: item.item.name,
        monotonicTime: TimeInterval(100 + idx * 5)
    )
}
usageLedger.flush()

func buildSwitcherModel() -> SwitcherCollectionModel {
    SwitcherModelBuilder(
        configurations: fixture.configurations,
        collectionApps: fixture.collectionApps,
        blockedIDs: fixture.blockedIDs,
        includeBlocked: false,
        runningItems: fixture.runningItems,
        everywhereMode: .separateTopRow,
        quickAccessKey: BenchmarkFixture.quickAccessKey,
        searchOnlyKey: BenchmarkFixture.searchOnlyKey,
        allDesktopsAppIDs: fixture.allDesktopsIDs,
        everywhereConfiguration: fixture.everywhereConfiguration,
        itemForStoredApp: { entry, runningItem in
            if let runningItem {
                return runningItem.item
            }
            return SwitcherItem(
                id: entry.id,
                name: entry.name,
                application: nil,
                launchURL: URL(fileURLWithPath: entry.id),
                iconPath: entry.id
            )
        },
        sortItems: { lhs, rhs in
            let lhsScore = fixture.usageOrder[lhs.id] ?? 0
            let rhsScore = fixture.usageOrder[rhs.id] ?? 0
            if lhsScore != rhsScore {
                return lhsScore > rhsScore
            }
            if lhs.isRunning != rhs.isRunning {
                return lhs.isRunning
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        },
        identityQueryForStoredID: { storedID in
            SwitcherIdentityQuery.storedApp(
                storedID: storedID,
                stableID: storedID,
                equivalentIdentifiers: [storedID]
            )
        }
    ).buildModel()
}

let prebuiltModel = buildSwitcherModel()
let selectedRowIndex = SwitcherRowDisplayPlanner.selectedConfigurationRowIndex(
    rows: prebuiltModel.rows,
    selectedConfigurationID: fixture.configurations[1].id
)
let displayedPlans = SwitcherRowDisplayPlanner.displayedRows(
    rows: prebuiltModel.rows,
    selectedIndex: selectedRowIndex,
    returnIndexFromEverywhere: nil,
    selectedConfigurationID: fixture.configurations[1].id
)
let displayedRows: [(row: SwitcherCollectionRow, role: String)] = displayedPlans.map {
    (prebuiltModel.rows[$0.rowIndex], $0.role)
}
let selectedRowID = prebuiltModel.rows[selectedRowIndex].configuration.id

func computeLayoutMetrics(
    for rows: [(row: SwitcherCollectionRow, role: String)],
    selectedID: UUID
) -> SwitcherLayoutMetrics {
    SwitcherLayoutEngine(
        visibleFrame: fixture.visibleFrame,
        displayedRows: rows.map { SwitcherLayoutRow(row: $0.row, role: $0.role) },
        selectedRowID: selectedID,
        orderedDisplayIDs: fixture.displays.map(\.id),
        desktopNames: fixture.desktopNames,
        fitsIconSizesToAvailableSpace: true,
        fitToSpaceIconSizeRange: .defaultFitToSpace,
        usageIconSizeRange: .defaultUsage
    ).metrics()
}

func computeUsageScales(for rows: [(row: SwitcherCollectionRow, role: String)]) -> [[CGFloat]] {
    var uniqueKeys: Set<String> = []
    for rowInfo in rows {
        for item in rowInfo.row.items {
            uniqueKeys.insert(item.id)
        }
    }
    let scores = usageLedger.sizingScores(for: Array(uniqueKeys))
    return rows.map { rowInfo in
        SwitcherUsageSizingPolicy.scales(
            usageCounts: rowInfo.row.items.map { scores[$0.id] ?? 0 },
            range: .defaultUsage
        )
    }
}

func runPlacementPipeline(model: SwitcherCollectionModel) -> [SwitcherCollectionRow] {
    let sortItems: (SwitcherItem, SwitcherItem) -> Bool = { lhs, rhs in
        let l = fixture.usageOrder[lhs.id] ?? 0
        let r = fixture.usageOrder[rhs.id] ?? 0
        if l != r { return l > r }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    // Single-pass window discovery index over CGWindowInfo dictionaries (mirrors SwitcherPlacementService)
    let windowIDsByPID = SwitcherWindowInfoIndex.windowIDsByProcessID(from: fixture.windowInfoSnapshot)
    var knownByPID: [pid_t: SwitcherKnownWindows] = [:]
    knownByPID.reserveCapacity(fixture.processIDs.count)
    for pid in fixture.processIDs {
        let ids = Set(windowIDsByPID[pid] ?? [])
        knownByPID[pid] = SwitcherKnownWindowsBuilder.make(
            ids: ids,
            spaceIDsForWindowID: { wid in fixture.windowSpacesByID[wid] ?? [] }
        )
    }

    let formatter = SwitcherPlacementStatusFormatter { spaceID in
        guard let desc = fixture.spaceDescriptorsBySpaceID[spaceID] else { return nil }
        return SwitcherSpaceLocation(
            displayIndex: desc.order / 1_000,
            desktopNumber: desc.order % 1_000,
            spaceID: spaceID,
            label: desc.label
        )
    }
    for (idx, pid) in fixture.processIDs.prefix(12).enumerated() {
        let known = knownByPID[pid]!
        let expected = fixture.targetSpaceIDsByConfigurationID[fixture.configurations[idx % fixture.configurations.count].id]!
        let placements = known.ids.compactMap { wid -> SwitcherWindowPlacementSummary? in
            guard let set = known.spaceIDsByWindowID[wid], !set.isEmpty else { return nil }
            let sorted = Array(set).sorted()
            return SwitcherWindowPlacementSummary(
                windowID: wid,
                spaceIDs: sorted,
                expectedSpaceIDs: sorted.filter { expected.contains($0) },
                suggestedTargetSpaceID: set.isDisjoint(with: expected) ? expected.first : nil
            )
        }
        _ = formatter.status(appName: "App \(idx)", placements: placements, expectedSpaceIDs: expected)
    }

    let everywherePlan = SwitcherEverywhereWindowPlanner.plan(
        rows: model.rows,
        everywhereItems: model.everywhereItems,
        windowPerCollectionItemKeys: Set(model.everywhereItems.prefix(2).map(\.dedupeKey)),
        openWindowItemKeys: fixture.openWindowItemKeys,
        windowSpaceIDsByItemKey: fixture.spaceIDsByItemKey,
        targetSpaceIDsByConfigurationID: fixture.targetSpaceIDsByConfigurationID,
        sortItems: sortItems
    )
    return SwitcherUnexpectedItemPlanner.addingUnexpectedItems(
        to: everywherePlan.rows,
        candidates: model.rows.flatMap(\.items),
        everywhereItemKeys: Set(everywherePlan.everywhereItems.map(\.dedupeKey)),
        spaceIDsByItemKey: fixture.spaceIDsByItemKey,
        targetSpaceIDsByConfigurationID: fixture.targetSpaceIDsByConfigurationID,
        spaceDescriptorsBySpaceID: fixture.spaceDescriptorsBySpaceID,
        sortItems: sortItems
    )
}

func runSearchSequence(model: SwitcherCollectionModel) -> Int {
    let row = model.rows[selectedRowIndex]
    let additional = SwitcherSearchEngine.additionalItems(
        from: model.rows,
        excluding: row.configuration.id
    )
    var totalMatches = 0
    for query in ["f", "fi", "fir", "fire", "code", "term"] {
        let matches = SwitcherSearchEngine.results(
            query: query,
            collectionItems: row.items,
            everywhereItems: model.everywhereItems,
            searchOnlyItems: model.searchOnlyItems,
            additionalItems: additional
        )
        totalMatches += matches.count
    }
    return totalMatches
}

// Real AppKit rendering harness mirroring SwitcherRenderingController + SwitcherIconViewFactory
let renderHarness = BenchmarkRendererHarness()

func renderCurrentSwitcher(
    rows: [(row: SwitcherCollectionRow, role: String)],
    activeRowID: UUID,
    selectedRowIdx: Int,
    selectedItemIdx: Int,
    metrics: SwitcherLayoutMetrics,
    scalesByRow: [[CGFloat]]
) {
    renderHarness.render(
        fixture: fixture,
        rows: rows,
        activeRowID: activeRowID,
        selectedRowIdx: selectedRowIdx,
        selectedItemIdx: selectedItemIdx,
        metrics: metrics,
        scalesByRow: scalesByRow
    )
}

let precomputedMetrics = computeLayoutMetrics(for: displayedRows, selectedID: selectedRowID)
let precomputedScales = computeUsageScales(for: displayedRows)

// Run all benchmarks
var results: [BenchmarkResult] = []
var sink = 0

results.append(BenchmarkRunner.measure(name: "model_build", category: "component", warmup: 8, iterations: 60) {
    let model = buildSwitcherModel()
    sink &+= model.rows.count
})

results.append(BenchmarkRunner.measure(name: "usage_sizing", category: "component", warmup: 8, iterations: 60) {
    let scales = computeUsageScales(for: displayedRows)
    sink &+= scales.count
})

results.append(BenchmarkRunner.measure(name: "layout_metrics", category: "component", warmup: 8, iterations: 60) {
    let metrics = computeLayoutMetrics(for: displayedRows, selectedID: selectedRowID)
    sink &+= metrics.iconColumns
})

results.append(BenchmarkRunner.measure(name: "placement_pipeline", category: "component", warmup: 8, iterations: 60) {
    let rows = runPlacementPipeline(model: prebuiltModel)
    sink &+= rows.count
})

results.append(BenchmarkRunner.measure(name: "search_sequence_6q", category: "component", warmup: 8, iterations: 60) {
    sink &+= runSearchSequence(model: prebuiltModel)
})

let altSelectedRowIndex = SwitcherRowDisplayPlanner.selectedConfigurationRowIndex(
    rows: prebuiltModel.rows,
    selectedConfigurationID: fixture.configurations[5].id
)
let altDisplayedPlans = SwitcherRowDisplayPlanner.displayedRows(
    rows: prebuiltModel.rows,
    selectedIndex: altSelectedRowIndex,
    returnIndexFromEverywhere: nil,
    selectedConfigurationID: fixture.configurations[5].id
)
let altDisplayedRows: [(row: SwitcherCollectionRow, role: String)] = altDisplayedPlans.map {
    (prebuiltModel.rows[$0.rowIndex], $0.role)
}
let altSelectedRowID = prebuiltModel.rows[altSelectedRowIndex].configuration.id
let altMetrics = computeLayoutMetrics(for: altDisplayedRows, selectedID: altSelectedRowID)
let altScales = computeUsageScales(for: altDisplayedRows)

results.append(BenchmarkRunner.measure(name: "render_full_4rows", category: "component", warmup: 5, iterations: 30) {
    renderCurrentSwitcher(
        rows: displayedRows,
        activeRowID: selectedRowID,
        selectedRowIdx: 2,
        selectedItemIdx: 0,
        metrics: precomputedMetrics,
        scalesByRow: precomputedScales
    )
})

var toggleRowSwitch = false
results.append(BenchmarkRunner.measure(name: "render_row_switch", category: "composite", warmup: 5, iterations: 30) {
    toggleRowSwitch.toggle()
    if toggleRowSwitch {
        renderCurrentSwitcher(
            rows: altDisplayedRows,
            activeRowID: altSelectedRowID,
            selectedRowIdx: 2,
            selectedItemIdx: 1,
            metrics: altMetrics,
            scalesByRow: altScales
        )
    } else {
        renderCurrentSwitcher(
            rows: displayedRows,
            activeRowID: selectedRowID,
            selectedRowIdx: 2,
            selectedItemIdx: 0,
            metrics: precomputedMetrics,
            scalesByRow: precomputedScales
        )
    }
})

// Composite 1: End-to-end Option+Tab open frame
results.append(BenchmarkRunner.measure(name: "composite_open_frame", category: "composite", warmup: 5, iterations: 25) {
    let model = buildSwitcherModel()
    let selIdx = SwitcherRowDisplayPlanner.selectedConfigurationRowIndex(
        rows: model.rows,
        selectedConfigurationID: fixture.configurations[1].id
    )
    let plans = SwitcherRowDisplayPlanner.displayedRows(
        rows: model.rows,
        selectedIndex: selIdx,
        returnIndexFromEverywhere: nil,
        selectedConfigurationID: fixture.configurations[1].id
    )
    let rows = plans.map { (model.rows[$0.rowIndex], $0.role) }
    let activeID = model.rows[selIdx].configuration.id
    let metrics = computeLayoutMetrics(for: rows, selectedID: activeID)
    let scales = computeUsageScales(for: rows)
    renderCurrentSwitcher(
        rows: rows,
        activeRowID: activeID,
        selectedRowIdx: 2,
        selectedItemIdx: 0,
        metrics: metrics,
        scalesByRow: scales
    )
})

// Composite 2: End-to-end search keystroke (filter + layout + render)
results.append(BenchmarkRunner.measure(name: "composite_search_step", category: "composite", warmup: 5, iterations: 25) {
    let row = prebuiltModel.rows[selectedRowIndex]
    let additional = SwitcherSearchEngine.additionalItems(
        from: prebuiltModel.rows,
        excluding: row.configuration.id
    )
    let matched = SwitcherSearchEngine.results(
        query: "fi",
        collectionItems: row.items,
        everywhereItems: prebuiltModel.everywhereItems,
        searchOnlyItems: prebuiltModel.searchOnlyItems,
        additionalItems: additional
    )
    var updatedRows = displayedRows
    updatedRows[2].row.items = matched
    let metrics = computeLayoutMetrics(for: updatedRows, selectedID: selectedRowID)
    let scales = computeUsageScales(for: updatedRows)
    renderCurrentSwitcher(
        rows: updatedRows,
        activeRowID: selectedRowID,
        selectedRowIdx: 2,
        selectedItemIdx: 0,
        metrics: metrics,
        scalesByRow: scales
    )
})

if sink == -1 { print("never") }

let components = results.filter { $0.category == "component" }
let report = BenchmarkReport(
    timestamp: ISO8601DateFormatter().string(from: Date()),
    results: results,
    componentAverageMs: components.reduce(0) { $0 + $1.meanMs } / Double(components.count),
    compositeOpenMs: results.first { $0.name == "composite_open_frame" }?.meanMs ?? 0,
    compositeSearchMs: results.first { $0.name == "composite_search_step" }?.meanMs ?? 0
)

var baselineReport: BenchmarkReport?
if let compareBaselinePath,
   let data = try? Data(contentsOf: URL(fileURLWithPath: compareBaselinePath)) {
    baselineReport = try? JSONDecoder().decode(BenchmarkReport.self, from: data)
}

BenchmarkRunner.printReport(report, baseline: baselineReport)

if let saveBaselinePath {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(report)
    try data.write(to: URL(fileURLWithPath: saveBaselinePath))
    print("\nSaved benchmark report to \(saveBaselinePath)")
}
