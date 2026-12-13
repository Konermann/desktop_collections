import Foundation

func testSwitcherUsageSizingStaysBounded() throws {
    try expect(
        SwitcherUsageSizingPolicy.scale(usageCount: 0, maximumUsageCount: 0) == 1,
        "icons should keep their normal size before usage has been recorded"
    )

    let unused = SwitcherUsageSizingPolicy.scale(usageCount: 0, maximumUsageCount: 40)
    let occasional = SwitcherUsageSizingPolicy.scale(usageCount: 2, maximumUsageCount: 40)
    let frequent = SwitcherUsageSizingPolicy.scale(usageCount: 40, maximumUsageCount: 40)
    try expect(unused == 0.70, "unused apps should use the configured default lower bound")
    try expect(occasional > unused && occasional < frequent, "usage should increase icon size monotonically")
    try expect(frequent == 1.30, "the most-used app should use the configured default upper bound")

    let customRange = SwitcherIconSizeRange(minimum: 0.85, maximum: 1.15)
    try expect(
        SwitcherUsageSizingPolicy.scale(usageCount: 0, maximumUsageCount: 40, range: customRange) == 0.85,
        "usage sizing should respect a custom lower bound"
    )
    try expect(
        SwitcherUsageSizingPolicy.scale(usageCount: 40, maximumUsageCount: 40, range: customRange) == 1.15,
        "usage sizing should respect a custom upper bound"
    )
}

func testSwitcherUsageBatchSizingMatchesScalarPolicy() throws {
    let usageCounts = [0, 2, 40, 5]
    let range = SwitcherIconSizeRange(minimum: 0.85, maximum: 1.15)
    let batchScales = SwitcherUsageSizingPolicy.scales(
        usageCounts: usageCounts,
        range: range
    )
    let expectedScales = usageCounts.map { usageCount in
        SwitcherUsageSizingPolicy.scale(
            usageCount: usageCount,
            maximumUsageCount: 40,
            range: range
        )
    }

    try expect(batchScales == expectedScales, "batch usage sizing should match the scalar policy for every item")
    try expect(
        SwitcherUsageSizingPolicy.scales(usageCounts: [0, 0]) == [1, 1],
        "a batch without usage history should keep every icon at its normal size"
    )
    try expect(
        SwitcherUsageSizingPolicy.scales(usageCounts: []).isEmpty,
        "an empty row should produce no usage scales"
    )
}

func testSwitcherUsageTrackingStaysBounded() throws {
    var counts: [String: Int] = [:]
    for index in 0..<(SwitcherUsageSizingPolicy.maximumTrackedApps + 20) {
        counts = SwitcherUsageSizingPolicy.recordingUsage(for: "app-\(index)", in: counts)
    }
    try expect(
        counts.count == SwitcherUsageSizingPolicy.maximumTrackedApps,
        "usage history should retain only the bounded number of apps"
    )

    var decayingCounts = ["frequent": SwitcherUsageSizingPolicy.countDecayThreshold - 1]
    decayingCounts = SwitcherUsageSizingPolicy.recordingUsage(for: "frequent", in: decayingCounts)
    try expect(
        decayingCounts["frequent"] == SwitcherUsageSizingPolicy.countDecayThreshold / 2,
        "large usage counts should decay before they can grow without bound"
    )
}
