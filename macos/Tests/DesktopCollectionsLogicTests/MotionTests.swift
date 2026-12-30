import AppKit

private struct CurveFixture: Decodable {
    struct Limits: Decodable {
        var time: [Double]
        var waveTime: [Double]
        var strength: [Double]
    }

    struct FollowCase: Decodable {
        var name: String
        var time: Double
        var start: Double
        var speed: Double
        var goal: Double
        /// Each has a time, a place and a speed.
        var expected: [[Double]]
    }

    var standard: [String: Double]
    var limits: Limits
    var followCases: [FollowCase]
    var travel: [[Double]]
    var leaning: [[Double]]
    var lightAtRest: [Double]
    /// Each has a place of the pointer and the light.
    var light: [[Double]]
}

func testMovementsPassTheSharedCases() throws {
    let shared = try fixture("motion-cases.json", as: CurveFixture.self)
    let standard = Dictionary(uniqueKeysWithValues: MotionKind.allCases.map { ($0.rawValue, $0.standard.time) })
    try expect(standard == shared.standard, "both apps should be equally fast, not \(standard)")
    for kind in MotionKind.allCases {
        let limits = kind == .wave ? shared.limits.waveTime : shared.limits.time
        try expect([kind.times.lowerBound, kind.times.upperBound] == limits, "\(kind) has other limits")
        try expect(kind.standard.strength == 1, "the standard is 100%")
    }
    try expect([MotionKind.strengths.lowerBound, MotionKind.strengths.upperBound] == shared.limits.strength, "strengths have other limits")

    for example in shared.followCases {
        for moment in example.expected {
            // It does not matter how many pictures there are on the way.
            for pictures in [1, 7, 60] {
                var place = Soft(value: example.start, speed: example.speed)
                for _ in 0..<pictures {
                    place.follow(example.goal, time: example.time, for: moment[0] / Double(pictures))
                }
                try expect(
                    abs(place.value - moment[1]) < 0.01 && abs(place.speed - moment[2]) < 0.05,
                    "\(example.name) after \(moment[0]) s: expected \(moment), got \(place)"
                )
            }
        }
    }
    for moment in shared.travel {
        try expect(abs(Smootherstep.value(moment[0]) - moment[1]) < 0.0001, "after \(moment[0]) of the way")
    }
    for moment in shared.leaning {
        try expect(abs(Motion.lean(at: moment[0]) - moment[1]) < 0.0001, "leaning at \(moment[0])")
    }
    for place in stride(from: 0, through: 300, by: 7) {
        let lean = Motion.lean(to: CGFloat(place), in: 300, reach: 1.5)
        try expect((lean * 2).rounded() == lean * 2 && abs(lean) <= 1.5, "text should only rest on whole pixels, not at \(lean)")
    }
}

func testLightFollowsThePointerAcrossABubble() throws {
    let shared = try fixture("motion-cases.json", as: CurveFixture.self)
    let disc = BubbleLayout.Disc(center: CGPoint(x: 300, y: 200), radius: 80)
    try expect(BubbleLight.goal(from: nil, on: disc) == SIMD2(shared.lightAtRest), "without a pointer, it comes from the upper left")
    for example in shared.light {
        let place = SIMD2(disc.center) + SIMD2(example[0], example[1]) * disc.radius
        let light = BubbleLight.goal(from: place, on: disc)
        try expect((light - SIMD2(example[2], example[3])).length < 0.0001, "the light from \(example) is \(light)")
    }

    // A fast pointer, once through the middle and once a bit above it.
    for height in [0.0, 12] {
        var lights = SoftValues<Int, SIMD2<Double>>()
        func light(_ x: Double) -> [Int: SIMD2<Double>] {
            [0: BubbleLight.goal(from: SIMD2(disc.center) + SIMD2(x, height), on: disc)]
        }
        lights.follow(light(-200))
        try expect(lights[0].x < -0.9 && !lights.isMoving, "a new bubble should have its light at once")
        var weakest = 1.0
        for picture in 0..<240 {
            let last = lights[0]
            lights.follow(light(min(-200 + Double(picture) * 80, 200)))
            lights.step(by: 1 / 120, time: 0.6)
            try expect((lights[0] - last).length < 0.07, "picture \(picture): the light should not jump from \(last) to \(lights[0])")
            weakest = min(weakest, lights[0].length)
        }
        try expect(weakest < 0.35, "it should fade on the way to the other side, not turn around with \(weakest)")
        try expect(lights[0].x > 0.9 && !lights.isMoving, "it should arrive there")
    }
}

func testNothingJumpsOrSwings() throws {
    var place = Soft<Double>()
    var last = place
    for picture in 1...240 {
        // Somebody changes their mind on the way.
        let goal = picture < 30 ? 100.0 : 40
        place.follow(goal, time: 0.6, for: 1 / 120)
        try expect(abs(place.speed - last.speed) < 100, "picture \(picture): the speed should change step by step")
        try expect(place.value < 100, "nothing should go too far")
        last = place
    }
    try expect(abs(place.value - 40) < 0.01 && abs(place.speed) < 0.1, "it should arrive")
    // The first picture after a change only starts to move.
    var start = Soft<Double>()
    start.follow(100, time: 0.6, for: 1 / 120)
    try expect(start.value > 0 && start.value < 1, "a movement should start softly, but it went \(start.value) at once")
}

/// Runs a test with sliders of the test app that are back at the standard afterwards.
private func withSliders(_ test: (MotionSettingsController) throws -> Void) rethrows {
    let controller = testApp.motionSettingsController
    controller.resetAll()
    defer { controller.resetAll() }
    try test(controller)
}

func testSlidersTuneTheAnimations() throws {
    try withSliders { sliders in
        try expect(testApp.settings.motion == nil && Motion.changes.isEmpty, "nothing should be tuned in the beginning")
        sliders.set(MotionFeel(time: 0.913, strength: 0.52), of: .lean)
        try expect(Motion[.lean] == MotionFeel(time: 0.9, strength: 0.5), "sliders should stop at round numbers: \(Motion[.lean])")
        try expect(testApp.settings.motion == [.lean: Motion[.lean]], "only what is different should be saved")
        sliders.set(MotionFeel(time: 90), of: .wave)
        try expect(Motion[.wave].time == 30 && Motion.haste(of: .wave) == 0.3, "waves should not get slower than that")
        try expect(sliders.text.contains("Leaning: 0.90 s, 50%") && sliders.text.contains("Waves: 30.0 s, 100%"), sliders.text)
        try expect(sliders.text.contains("New places: 0.70 s\n"), "a new place has no strength")

        sliders.set(MotionFeel(time: 0.61, strength: 1.01), of: .lean)
        try expect(testApp.settings.motion?[.lean] == nil, "the standard needs no place in the file")
        sliders.reset(.wave)
        try expect(testApp.settings.motion == nil && Motion[.wave].time == 9, "a reset should bring the standard back")
    }
}

func testTunedAnimationsAreSaved() throws {
    var settings = AppSettings(selectedConfigurationID: nil, configurations: [
        DesktopConfiguration(id: UUID(), name: "Work", assignments: ["m1": 1])
    ])
    settings.motion = [.follow: MotionFeel(time: 0.4, strength: 0.75)]
    let data = try JSONEncoder().encode(settings)
    try expect(try JSONDecoder().decode(AppSettings.self, from: data).motion == settings.motion, "tuned animations should come back")

    func read(_ motion: String) throws -> [MotionKind: MotionFeel]? {
        var file = try require(JSONSerialization.jsonObject(with: data) as? [String: Any], "settings should be an object")
        file["motion"] = try JSONSerialization.jsonObject(with: Data(motion.utf8))
        return try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: file)).motion
    }
    let read = try read(#"{"somethingNew": {"time": 1}, "wave": {"time": 1e9, "strength": -4}, "page": {"strength": 0.5}}"#)
    try expect(read == [
        .wave: MotionFeel(time: 30, strength: 0), .page: MotionFeel(time: 0.45, strength: 0.5)
    ], "strange numbers should be limited, and what this version does not know should be left out: \(String(describing: read))")

    SettingsReset.resetPreferences(&settings)
    try expect(settings.motion == nil, "a reset should bring back the standard")
}

func testTheSlidersStayOnTheDisplay() throws {
    let screen = NSRect(x: 0, y: 0, width: 1500, height: 940), size = NSSize(width: 330, height: 470)
    for window in [NSRect(x: 50, y: 100, width: 1060, height: 800), NSRect(x: 420, y: 60, width: 1060, height: 830), screen] {
        let panel = NSRect(origin: MotionSettingsController.origin(of: size, beside: window, on: screen), size: size)
        try expect(screen.contains(panel), "the panel should be visible: \(panel)")
        try expect(panel.maxY == window.maxY, "both should start at the same height")
        try expect(window.maxX + size.width > screen.maxX || panel.minX > window.maxX, "with enough space, nothing should be covered")
    }
}

func testPreviewWaitsUntilThePointerRests() throws {
    let preview = SwitcherPreviewModel(app: testApp)
    var place = CGPoint.zero
    preview.pointer = { place }
    let first = SwitcherPreviewRenderer.Variant.option(.fitsIcons, isOn: false), second = SwitcherPreviewRenderer.Variant.quickAccess(.hidden)
    var changes = 0
    let observer = preview.$variant.dropFirst().sink { _ in changes += 1 }
    defer { observer.cancel() }
    func wait(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    for option in [first, second, first, second] {
        preview.point(at: option, isPointedAt: true)
        wait(0.02)
        preview.point(at: option, isPointedAt: false)
    }
    wait(0.12)
    try expect(changes == 0 && preview.variant == nil, "options that the pointer only passes should change nothing")
    preview.point(at: first, isPointedAt: true)
    for _ in 0..<12 {
        place.x += 4
        wait(0.02)
    }
    try expect(changes == 0, "a long way over an option is no rest")
    preview.point(at: first, isPointedAt: false)
    wait(0.12)

    preview.point(at: first, isPointedAt: true)
    wait(0.12)
    try expect(preview.variant == first, "the option below the pointer should be visible")
    // The next one arrives before the first one says that the pointer is gone.
    preview.point(at: second, isPointedAt: true)
    preview.point(at: first, isPointedAt: false)
    wait(0.12)
    try expect(preview.variant == first, "a change should be complete before the next one")
    wait(Motion[.highlight].time)
    try expect(preview.variant == second && changes == 2, "then the next option should follow")

    preview.showSettings()
    try expect(preview.variant == nil, "a click should show its result at once")
    wait(0.1)
    try expect(preview.variant == nil, "it should stay visible while the pointer is still there")
}
