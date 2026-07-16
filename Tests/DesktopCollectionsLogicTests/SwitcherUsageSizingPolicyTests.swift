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
