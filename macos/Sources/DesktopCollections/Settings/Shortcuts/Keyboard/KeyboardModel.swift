import AppKit

/// Something that the user can do with some keys.
struct KeyAction: Identifiable, Equatable {
    enum ID: Hashable {
        case shortcut(ShortcutKind), collections
        /// Only while the switcher is open.
        case select, browse, quickAccess, search, open, close

        fileprivate var isInSwitcher: Bool {
            switch self {
            case .shortcut, .collections: false
            default: true
            }
        }

        var title: String {
            switch self {
            case .shortcut(let kind): kind.title
            case .collections: "Collection 1 to 10"
            case .select: "Select an app"
            case .browse: "Look into another collection"
            case .quickAccess: "Jump to Quick Access"
            case .search: "Search"
            case .open: "Open the app"
            case .close: "Close"
            }
        }
    }

    let id: ID
    /// All of these keys are held.
    var held: Set<UInt16> = []
    /// One of these keys completes it.
    var choices: Set<UInt16>

    /// All of its keys, or only those that are still possible after some of them.
    fileprivate func keys(with some: Set<UInt16>) -> Set<UInt16> {
        let chosen = choices.intersection(some)
        return held.union(chosen.isEmpty ? choices : chosen)
    }

    fileprivate func title(with some: Set<UInt16>) -> String {
        if id == .collections, choices.intersection(some).count == 1,
           let index = KeyCode.digits.firstIndex(where: some.contains) {
            return "Collection \(index + 1)"
        }
        return id.title
    }

    /// Whether these keys do it, or are the beginning of it.
    fileprivate func matches(_ pressed: Set<UInt16>) -> Bool {
        let rest = pressed.subtracting(held)
        return rest.isEmpty || held.isSubset(of: pressed) && rest.isSubset(of: choices)
    }
}

/// Decides which keys of the drawn keyboard are lit: those of the action under the pointer, or those that go
/// with the keys that somebody holds.
final class KeyboardModel: ObservableObject {
    enum Look: Equatable {
        case plain
        /// Part of a shortcut that works everywhere.
        case used
        /// Part of what the user looks at.
        case lit
        /// Held on the real keyboard.
        case pressed
    }

    @Published private(set) var labels: KeyboardLabels
    @Published private(set) var plan: KeyboardPlan
    @Published private(set) var pressed: Set<UInt16> = [] { didSet { light() } }
    @Published var pointedAction: KeyAction.ID? { didSet { light() } }
    @Published var pointedKey: UInt16? { didSet { light() } }
    /// Somebody chooses new keys, so what they do now does not matter.
    @Published var isRecording = false { didSet { light() } }
    @Published private(set) var actions: [KeyAction] = [] { didSet { light() } }
    /// The lines of the list that are lit.
    @Published private(set) var litActions: Set<KeyAction.ID> = []

    init(labels: KeyboardLabels = .current()) {
        self.labels = labels
        plan = KeyboardPlan(labels.shape)
    }

    func setLabels(_ labels: KeyboardLabels) {
        if labels != self.labels {
            self.labels = labels
            plan = KeyboardPlan(labels.shape)
        }
    }

    func setShortcuts(_ shortcuts: [ShortcutKind: KeyboardShortcut]) {
        func own(_ kinds: [ShortcutKind]) -> [KeyAction] {
            kinds.compactMap { kind in
                shortcuts[kind].map { KeyAction(id: .shortcut(kind), held: $0.modifierKeys, choices: [$0.keyCode]) }
            }
        }
        // As in the list.
        let collections = KeyAction(id: .collections, held: [KeyCode.control, KeyCode.option], choices: Set(KeyCode.digits))
        let actions = own([.windowSwitcher, .next, .previous]) + [collections] + own([.restore, .show]) + Self.inSwitcher
        if actions != self.actions {
            self.actions = actions
        }
    }

    private static let letters: [UInt16] = [
        12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 0, 1, 2, 3, 5, 4, 38, 40, 37, 6, 7, 8, 9, 11, 45, 46
    ]

    private static let inSwitcher = [
        KeyAction(id: .select, choices: [KeyCode.tab, KeyCode.left, KeyCode.right]),
        KeyAction(id: .browse, choices: [KeyCode.up, KeyCode.down]),
        KeyAction(id: .quickAccess, choices: [KeyCode.command]),
        KeyAction(id: .search, choices: Set(letters)),
        KeyAction(id: .open, choices: [KeyCode.returnKey]),
        KeyAction(id: .close, choices: [KeyCode.escape])
    ]

    // MARK: What is lit

    /// The keys that the user holds or points at. The pointer rests on something nearly always, so it comes second.
    private var chosenKeys: Set<UInt16> {
        let keys = !pressed.isEmpty ? pressed : pointedAction == nil ? Set([pointedKey].compactMap { $0 }) : []
        return Set(keys.map(Self.leftKey))
    }

    /// What the user looks at right now.
    var shownActions: [KeyAction] {
        let keys = chosenKeys
        return actions.filter { action in
            if isRecording {
                false
            } else if !pressed.isEmpty {
                action.matches(keys)
            } else if let pointedAction {
                action.id == pointedAction
            } else {
                !action.held.union(action.choices).isDisjoint(with: keys)
            }
        }
    }

    private func light() {
        let new = Set(shownActions.map(\.id))
        if new != litActions {
            litActions = new
        }
    }

    /// What the lit keys do, in one line.
    var explanation: String {
        if isRecording {
            return "Press the new keys. The blue ones are taken."
        }
        let shown = shownActions
        guard !shown.isEmpty else {
            return pointedKey == nil && pressed.isEmpty
                ? "Point at a shortcut, or hold some keys to see what they do."
                : "Free for a shortcut."
        }
        let keys = chosenKeys
        func titles(inSwitcher: Bool) -> String? {
            let actions = shown.filter { $0.id.isInSwitcher == inSwitcher }
            return actions.isEmpty ? nil : actions.map { $0.title(with: keys) }.joined(separator: " · ")
        }
        return [titles(inSwitcher: false), titles(inSwitcher: true).map { "In the switcher: \($0)" }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// How each key looks that is not plain.
    var looks: [UInt16: Look] {
        var looks: [UInt16: Look] = [:]
        let shown = shownActions
        if shown.isEmpty {
            actions.filter { !$0.id.isInSwitcher }.flatMap { $0.keys(with: []) }.forEach { looks[$0] = .used }
        } else {
            let keys = chosenKeys
            shown.flatMap { $0.keys(with: keys) }.forEach { looks[$0] = .lit }
        }
        pressed.forEach { looks[$0] = .pressed }
        return looks
    }

    /// The keys at the right side do the same.
    static func leftKey(_ code: UInt16) -> UInt16 {
        switch code {
        case KeyCode.rightCommand: KeyCode.command
        case KeyCode.rightShift: KeyCode.shift
        case KeyCode.rightOption: KeyCode.option
        case KeyCode.rightControl: KeyCode.control
        default: code
        }
    }

    // MARK: The real keyboard

    func follow(_ event: NSEvent) {
        if let type = event.cgEvent?.getIntegerValueField(.keyboardEventKeyboardType),
           type != 0, type != Int64(labels.keyboardType) {
            // Another keyboard, which can have another shape.
            setLabels(KeyboardLabels(keyboardType: UInt32(truncatingIfNeeded: type)))
        }
        var pressed = pressed
        switch event.type {
        case .keyDown: pressed.insert(event.keyCode)
        case .keyUp: pressed.remove(event.keyCode)
        default: pressed = held(event.modifierFlags, among: pressed)
        }
        set(pressed)
    }

    /// Another window may get the end of a key press.
    func forgetKeys() {
        set([])
    }

    /// macOS does not report the end of a key press while Command is held, so all others end with it.
    private func held(_ flags: NSEvent.ModifierFlags, among pressed: Set<UInt16>) -> Set<UInt16> {
        let modifiers = Self.modifiers.filter { flags.rawValue & $0.mask != 0 }.map(\.code)
        let wasCommand = !pressed.isDisjoint(with: [KeyCode.command, KeyCode.rightCommand])
        let others = pressed.subtracting(Self.modifiers.map(\.code))
        return Set(modifiers).union(wasCommand && !flags.contains(.command) ? [] : others)
    }

    private func set(_ pressed: Set<UInt16>) {
        if pressed != self.pressed {
            self.pressed = pressed
        }
    }

    /// The bits of `NSEvent.modifierFlags` that tell both sides apart.
    private static let modifiers: [(code: UInt16, mask: UInt)] = [
        (KeyCode.control, 0x1), (KeyCode.rightControl, 0x2000), (KeyCode.shift, 0x2), (KeyCode.rightShift, 0x4),
        (KeyCode.command, 0x8), (KeyCode.rightCommand, 0x10), (KeyCode.option, 0x20), (KeyCode.rightOption, 0x40),
        (KeyCode.function, NSEvent.ModifierFlags.function.rawValue)
    ]
}

private extension KeyboardShortcut {
    /// The keys of the modifiers, at the left side.
    var modifierKeys: Set<UInt16> {
        let flags = NSEvent.ModifierFlags(rawValue: modifierRawValue)
        let keys: [(NSEvent.ModifierFlags, UInt16)] = [
            (.control, KeyCode.control), (.option, KeyCode.option), (.shift, KeyCode.shift), (.command, KeyCode.command)
        ]
        return Set(keys.filter { flags.contains($0.0) }.map(\.1))
    }
}
