import Carbon

/// Where the keys of an Apple keyboard are. One is the width of a normal key.
struct KeyboardPlan: Equatable {
    /// Keyboards for the Americas, for Europe and most other places, and for Japan.
    enum Shape: Equatable {
        case ansi, iso, jis

        /// `type` is the number that macOS gives to each kind of keyboard.
        init(keyboardType type: UInt32) {
            switch Int(KBGetLayoutType(Int16(truncatingIfNeeded: type))) {
            case kKeyboardISO: self = .iso
            case kKeyboardJIS: self = .jis
            default: self = .ansi
            }
        }
    }

    struct Key: Identifiable, Equatable {
        /// The key code, or a large number for a key without one.
        let id: UInt16
        var frame: CGRect
        /// How much is missing at the lower left of a Return key that goes over two rows.
        var notch: CGFloat = 0
    }

    static let width: CGFloat = 14.5
    static let height: CGFloat = functionHeight + 5
    private static let functionHeight: CGFloat = 0.64

    let shape: Shape
    let keys: [Key]

    init(_ shape: Shape) {
        self.shape = shape
        let numbers: [UInt16] = [19, 20, 21, 23, 22, 26, 28, 25, 29]
        let top: [UInt16] = [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30]
        let middle: [UInt16] = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]
        let bottom: [UInt16] = [6, 7, 8, 9, 11, 45, 46, 43, 47, 44]
        let functions: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]

        var rows: [[(UInt16, CGFloat)]] = [[(KeyCode.escape, 1.5)] + Self.normal(functions + [KeyCode.power])]
        switch shape {
        case .ansi:
            rows.append(Self.normal([50, 18] + numbers + [27, 24]) + [(KeyCode.delete, 1.5)])
            rows.append([(KeyCode.tab, 1.5)] + Self.normal(top + [42]))
            rows.append([(KeyCode.capsLock, 1.75)] + Self.normal(middle) + [(KeyCode.returnKey, 1.75)])
            rows.append([(KeyCode.shift, 2.25)] + Self.normal(bottom) + [(KeyCode.rightShift, 2.25)])
        case .iso:
            rows.append(Self.normal([10, 18] + numbers + [27, 24]) + [(KeyCode.delete, 1.5)])
            rows.append([(KeyCode.tab, 1.5)] + Self.normal(top))
            rows.append([(KeyCode.capsLock, 1.75)] + Self.normal(middle + [42]))
            rows.append([(KeyCode.shift, 1.25)] + Self.normal([50] + bottom) + [(KeyCode.rightShift, 2.25)])
        case .jis:
            rows.append([(18, 1.5)] + Self.normal(numbers + [27, 24, 93, KeyCode.delete]))
            rows.append([(KeyCode.tab, 1.5)] + Self.normal(top))
            rows.append([(KeyCode.control, 1.75)] + Self.normal(middle + [42]))
            rows.append([(KeyCode.shift, 1.75)] + Self.normal(bottom + [94]) + [(KeyCode.rightShift, 1.75)])
        }
        rows.append(shape == .jis
            ? [(KeyCode.capsLock, 1), (KeyCode.option, 1), (KeyCode.command, 1.25), (102, 1), (KeyCode.space, 4),
               (104, 1), (KeyCode.rightCommand, 1.25), (KeyCode.function, 1)]
            : [(KeyCode.function, 1), (KeyCode.control, 1), (KeyCode.option, 1), (KeyCode.command, 1.25),
               (KeyCode.space, 5), (KeyCode.rightCommand, 1.25), (KeyCode.rightOption, 1)])

        var keys: [Key] = []
        var y: CGFloat = 0
        for (index, row) in rows.enumerated() {
            let height = index == 0 ? Self.functionHeight : 1
            var x: CGFloat = 0
            for (code, width) in row {
                keys.append(Key(id: code, frame: CGRect(x: x, y: y, width: width, height: height)))
                x += width
            }
            y += height
        }
        if shape != .ansi {
            let area = CGRect(x: Self.width - 1, y: Self.functionHeight + 1, width: 1, height: 2)
            keys.append(Key(id: KeyCode.returnKey, frame: area, notch: 0.25))
        }
        let arrows: [(UInt16, CGFloat, CGFloat)] = [
            (KeyCode.left, 3, 0.5), (KeyCode.up, 2, 0), (KeyCode.down, 2, 0.5), (KeyCode.right, 1, 0.5)
        ]
        keys += arrows.map { code, fromRight, below in
            Key(id: code, frame: CGRect(x: Self.width - fromRight, y: y - 1 + below, width: 1, height: 0.5))
        }
        self.keys = keys
    }

    /// - Parameter place: In widths of a normal key. A high Return key comes last, so the key beside its notch goes first.
    func key(at place: CGPoint) -> Key? {
        keys.first { $0.frame.contains(place) }
    }

    private static func normal(_ codes: [UInt16]) -> [(UInt16, CGFloat)] {
        codes.map { ($0, 1) }
    }
}

/// The numbers of the keys that look the same on each keyboard.
enum KeyCode {
    static let returnKey: UInt16 = 36
    static let tab: UInt16 = 48
    static let space: UInt16 = 49
    static let delete: UInt16 = 51
    static let escape: UInt16 = 53
    static let rightCommand: UInt16 = 54
    static let command: UInt16 = 55
    static let shift: UInt16 = 56
    static let capsLock: UInt16 = 57
    static let option: UInt16 = 58
    static let control: UInt16 = 59
    static let rightShift: UInt16 = 60
    static let rightOption: UInt16 = 61
    static let rightControl: UInt16 = 62
    static let function: UInt16 = 63
    static let forwardDelete: UInt16 = 117
    static let left: UInt16 = 123
    static let right: UInt16 = 124
    static let down: UInt16 = 125
    static let up: UInt16 = 126
    /// Touch ID has no number of its own.
    static let power: UInt16 = 1000

    /// The keys for 1 to 9 and 0.
    static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]
}
