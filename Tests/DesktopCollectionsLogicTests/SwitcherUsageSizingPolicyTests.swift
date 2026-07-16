import Foundation

func testSwitcherUsageSizingStaysBounded() throws {
    try expect(SwitcherUsageSizingPolicy.minimumScale == 0.70, "usage sizing should shrink to 0.70x")
    try expect(SwitcherUsageSizingPolicy.maximumScale == 1.30, "usage sizing should grow to 1.30x")
    try expect(
        SwitcherUsageSizingPolicy.scale(usageCount: 0, maximumUsageCount: 0) == 1,
        "icons should keep their normal size before usage has been recorded"
    )

    let unused = SwitcherUsageSizingPolicy.scale(usageCount: 0, maximumUsageCount: 40)
    let occasional = SwitcherUsageSizingPolicy.scale(usageCount: 2, maximumUsageCount: 40)
    let frequent = SwitcherUsageSizingPolicy.scale(usageCount: 40, maximumUsageCount: 40)
    try expect(unused == SwitcherUsageSizingPolicy.minimumScale, "unused apps should use the lower bound")
    try expect(occasional > unused && occasional < frequent, "usage should increase icon size monotonically")
    try expect(frequent == SwitcherUsageSizingPolicy.maximumScale, "the most-used app should use the upper bound")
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
