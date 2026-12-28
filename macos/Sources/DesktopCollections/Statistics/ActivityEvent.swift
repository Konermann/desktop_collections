import Foundation

/// An app or a collection in the journal: the first digits of its fingerprint. That is enough to tell them apart, and
/// tells nobody a name or a path.
struct ActivityKey: Hashable {
    static let digits = 12
    let number: UInt64

    init(number: UInt64) {
        self.number = number
    }

    init?(fingerprint: String) {
        guard fingerprint.count >= Self.digits, let number = UInt64(fingerprint.prefix(Self.digits), radix: 16) else {
            return nil
        }
        self.number = number
    }

    /// - Parameter identifier: What the settings call the app or the collection.
    init?(identifier: String) {
        guard let fingerprint = UsageAppKey.fingerprint(for: identifier) else {
            return nil
        }
        self.init(fingerprint: fingerprint)
    }

    var text: String {
        let text = String(number, radix: 16)
        return String(repeating: "0", count: max(Self.digits - text.count, 0)) + text
    }
}

/// An app that was opened with Desktop Collections.
struct ActivityEvent: Equatable {
    /// An app in a collection.
    struct Place: Hashable {
        var app: ActivityKey
        var collection: ActivityKey?
    }

    /// Hours since 1970 on the clock of the user, so that ten o'clock stays ten o'clock after a journey.
    let hour: Int
    var place: Place
    /// The app that was in front before.
    var origin: Place?

    var day: Int {
        hour / 24
    }

    static func hour(of date: Date, in timeZone: TimeZone = .current) -> Int {
        let localTime = date.timeIntervalSince1970 + TimeInterval(timeZone.secondsFromGMT(for: date))
        return max(Int((localTime / 3_600).rounded(.down)), 0)
    }
}

/// One line of the journal: the hour, the app, its collection, the app before and the collection of that one, with tabs
/// between them. Something unknown is a "-".
extension ActivityEvent {
    var line: String {
        let keys = [place.app, place.collection, origin?.app, origin?.collection]
        return ([String(hour)] + keys.map { $0?.text ?? "-" }).joined(separator: "\t")
    }

    init?(line: Slice<UnsafeBufferPointer<UInt8>>) {
        var fields = Fields(rest: line)
        guard let hour = fields.next(radix: 10), hour < 10_000_000, let app = fields.next(radix: 16) else {
            return nil
        }
        let key = { (fields: inout Fields) in fields.next(radix: 16).map(ActivityKey.init) }
        let collection = key(&fields)
        let previousApp = key(&fields)
        let previousCollection = key(&fields)
        guard fields.areComplete else {
            return nil
        }
        self.hour = Int(hour)
        place = Place(app: ActivityKey(number: app), collection: collection)
        origin = previousApp.map { Place(app: $0, collection: previousCollection) }
    }

    /// Reads numbers without making a string of each, because a year has many thousand lines.
    private struct Fields {
        var rest: Slice<UnsafeBufferPointer<UInt8>>
        private(set) var areComplete = true

        init(rest: Slice<UnsafeBufferPointer<UInt8>>) {
            self.rest = rest
        }

        mutating func next(radix: UInt64) -> UInt64? {
            guard let first = rest.first else {
                areComplete = false
                return nil
            }
            let end = rest.firstIndex(of: UInt8(ascii: "\t")) ?? rest.endIndex
            let field = rest[rest.startIndex..<end]
            rest = end == rest.endIndex ? rest[end...] : rest[rest.index(after: end)...]
            if first == UInt8(ascii: "-"), field.count == 1 {
                return nil
            }
            var number: UInt64 = 0
            for character in field {
                guard let digit = Self.digit(character), digit < radix, number < 1 << 56 else {
                    areComplete = false
                    return nil
                }
                number = number * radix + digit
            }
            areComplete = areComplete && !field.isEmpty
            return number
        }

        private static func digit(_ character: UInt8) -> UInt64? {
            switch character {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): UInt64(character - UInt8(ascii: "0"))
            case UInt8(ascii: "a")...UInt8(ascii: "f"): UInt64(character - UInt8(ascii: "a") + 10)
            default: nil
            }
        }
    }
}
