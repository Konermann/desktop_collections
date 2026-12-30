import AppKit

/// The numbers that macOS gives to keyboards of Apple and of others: for the USA, for Europe and for Japan.
private let keyboardTypes: [(UInt32, KeyboardPlan.Shape)] = [
    (91, .ansi), (92, .iso), (93, .jis), (40, .ansi), (41, .iso), (42, .jis)
]

func testKeysFillTheDrawnKeyboard() throws {
    let whole = CGRect(x: 0, y: 0, width: KeyboardPlan.width, height: KeyboardPlan.height)
    for (type, shape) in keyboardTypes {
        let labels = KeyboardLabels(keyboardType: type)
        try expect(labels.shape == shape, "type \(type) should have the shape \(shape)")
        let plan = KeyboardPlan(shape), keys = plan.keys
        try expect(Set(keys.map(\.id)).count == keys.count, "\(shape): a key is there twice")
        for (index, key) in keys.enumerated() {
            try expect(whole.insetBy(dx: -0.001, dy: -0.001).contains(key.frame), "\(shape): key \(key.id) is outside")
            let hasLabel = labels[key.id]?.isEmpty == false
            try expect(hasLabel != [KeyCode.space, KeyCode.power].contains(key.id), "\(shape): the label of key \(key.id)")
            // The large Return key goes around the key at its left.
            for other in keys[(index + 1)...] where key.notch == 0 && other.notch == 0 {
                let common = key.frame.intersection(other.frame)
                try expect(common.isNull || common.width * common.height < 0.001, "\(shape): \(key.id) covers \(other.id)")
            }
        }
        for key in keys where key.notch == 0 {
            let middle = CGPoint(x: key.frame.midX, y: key.frame.midY)
            try expect(plan.key(at: middle)?.id == key.id, "\(shape): the pointer should find key \(key.id)")
        }
        if let large = keys.first(where: { $0.notch > 0 }) {
            let bottom = large.frame.maxY - 0.1
            try expect(plan.key(at: CGPoint(x: large.frame.maxX - 0.1, y: bottom))?.id == large.id, "\(shape): the Return key goes down there")
            let beside = plan.key(at: CGPoint(x: large.frame.minX + large.notch / 2, y: bottom))
            try expect(beside != nil && beside?.id != large.id, "\(shape): its notch belongs to the key beside it")
        }
        try expect(plan.key(at: CGPoint(x: whole.maxX - 0.5, y: whole.maxY - 0.75)) == nil, "\(shape): no key is there")
        // Only the places beside the upper arrow are free.
        let area = keys.reduce(0) { $0 + $1.frame.width * $1.frame.height - $1.notch }
        try expect(abs(area - (whole.width * whole.height - 1)) < 0.001, "\(shape): the keys take \(area)")
    }
}

func testKeysAndShortcutsShowEachOther() throws {
    let model = testKeyboard()
    try expect(model.looks[KeyCode.tab] == .used, "keys that work everywhere should be marked")
    try expect(model.looks[KeyCode.escape] == nil, "keys that only work in the switcher should not be marked")

    model.pointedAction = .shortcut(.next)
    try expect(model.looks == lit(KeyCode.control, KeyCode.option, KeyCode.right), "a shortcut should light up its keys")
    try expect(model.litActions == [.shortcut(.next)], "its line should be lit")
    model.pointedAction = nil
    try expect(model.litActions.isEmpty, "no line should stay lit")

    model.pointedKey = KeyCode.digits[2]
    try expect(model.looks == lit(KeyCode.control, KeyCode.option, KeyCode.digits[2]), "the other digits do something else")
    try expect(model.explanation == "Collection 3", model.explanation)
    model.pointedKey = KeyCode.up
    try expect(model.litActions == [.shortcut(.show), .browse], "both shortcuts with this key should be marked")
    try expect(model.explanation == "Open the settings · In the switcher: Look into another collection", model.explanation)
    model.pointedKey = KeyCode.capsLock
    try expect(model.shownActions.isEmpty && model.looks[KeyCode.tab] == .used, "a free key should change nothing")
}

func testHeldKeysShowWhatTheyDo() throws {
    let model = testKeyboard()
    // The pointer rests somewhere.
    model.pointedAction = .close
    try model.follow(flags(.option, side: 0x40))
    try expect(model.looks[KeyCode.rightOption] == .pressed, "the right Option key should go down, not the left one")
    try expect(model.looks[KeyCode.tab] == .lit, "Option is the beginning of the switcher")

    try model.follow(key(.keyDown, KeyCode.tab, .option))
    try expect(model.shownActions.map(\.id) == [.shortcut(.windowSwitcher)], "Option and Tab only do one thing")
    try model.follow(key(.keyUp, KeyCode.tab, .option))
    try model.follow(flags([.option, .control], side: 0x41))
    try model.follow(key(.keyDown, KeyCode.digits[9], [.option, .control]))
    try expect(model.explanation == "Collection 10", model.explanation)
    model.forgetKeys()
    try expect(model.pressed.isEmpty, "keys should not stay down when another window gets the keyboard")

    try model.follow(flags(.command, side: 0x8))
    try model.follow(key(.keyDown, 0, .command))
    try expect(model.explanation == "Free for a shortcut.", model.explanation)
    // macOS does not report the end of the letter.
    try model.follow(flags([], side: 0))
    try expect(model.pressed.isEmpty, "a letter should not stay down after Command")

    model.isRecording = true
    try model.follow(flags(.option, side: 0x20))
    try expect(model.shownActions.isEmpty, "while recording, the old meaning of the keys does not matter")
    try expect(model.looks[KeyCode.option] == .pressed && model.looks[KeyCode.tab] == .used, "taken keys should stay marked")
}

private func testKeyboard() -> KeyboardModel {
    func shortcut(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> KeyboardShortcut {
        KeyboardShortcut(keyCode: code, modifierRawValue: flags.rawValue, keyName: "")
    }
    let model = KeyboardModel(labels: KeyboardLabels(keyboardType: 92))
    model.setShortcuts([
        .windowSwitcher: shortcut(KeyCode.tab, .option),
        .next: shortcut(KeyCode.right, [.control, .option]),
        .show: shortcut(KeyCode.up, [.control, .option])
    ])
    return model
}

private func lit(_ codes: UInt16...) -> [UInt16: KeyboardModel.Look] {
    Dictionary(uniqueKeysWithValues: codes.map { ($0, .lit) })
}

/// `side` tells the left and the right keys apart.
private func flags(_ flags: NSEvent.ModifierFlags, side: UInt) throws -> NSEvent {
    try key(.flagsChanged, KeyCode.option, NSEvent.ModifierFlags(rawValue: flags.rawValue | side))
}

private func key(_ type: NSEvent.EventType, _ code: UInt16, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
    try require(NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
        characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code
    ), "a key press")
}
