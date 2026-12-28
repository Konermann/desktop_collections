import Foundation

/// A bubble on the page "Collections".
enum BubbleID: Hashable {
    case place(AppPlace)
    /// Running apps that are nowhere yet.
    case unsorted

    static let quickAccess = BubbleID.place(.quickAccess)
    static let searchOnly = BubbleID.place(.searchOnly)
    static let hidden = BubbleID.place(.hidden)

    static func collection(_ id: UUID) -> BubbleID {
        .place(.collection(id))
    }

    var place: AppPlace? {
        if case .place(let place) = self { place } else { nil }
    }

    var collectionID: UUID? {
        if case .place(.collection(let id)) = self { id } else { nil }
    }

    /// How the settings call it. Nothing for running apps, because they come and go.
    var settingsKey: String? {
        switch place {
        case .collection(let id): id.uuidString
        case .quickAccess: "quickAccess"
        case .searchOnly: "searchOnly"
        case .hidden: "hidden"
        case nil: nil
        }
    }
}

/// What the bubbles contain.
struct BubbleContent: Equatable {
    struct Bubble: Identifiable, Equatable {
        let id: BubbleID
        let name: String
        /// A few words that explain a bubble that is no collection.
        var note: String?
        let color: BubbleColor
        /// Whether the displays show the desktops of this collection right now.
        var isVisible = false
    }

    struct App: Identifiable, Equatable {
        let app: SettingsApp
        let bubbles: Set<BubbleID>

        var id: String {
            app.id
        }

        static func == (first: Self, second: Self) -> Bool {
            first.id == second.id && first.app.name == second.app.name && first.bubbles == second.bubbles &&
                first.app.opensWindowPerCollection == second.app.opensWindowPerCollection
        }
    }

    var bubbles: [Bubble] = []
    var apps: [App] = []

    subscript(id: BubbleID) -> Bubble? {
        bubbles.first { $0.id == id }
    }

    func app(_ id: String) -> App? {
        apps.first { $0.id == id }
    }

    func apps(in bubble: BubbleID) -> [App] {
        apps.filter { $0.bubbles.contains(bubble) }
    }
}

struct BubbleColor: Equatable {
    let hex: UInt32

    /// Without red and green, which have a meaning in the switcher. People with a color blindness can tell the first
    /// five apart, and all neighbors.
    static let collections = [0x8b5cf6, 0xf59e0b, 0x14b8a6, 0xdb2777, 0xa16207, 0x0891b2, 0x84cc16, 0xc026d3].map(BubbleColor.init)
    static let quickAccess = BubbleColor(hex: 0x0a84ff)
    static let searchOnly = BubbleColor(hex: 0x8e8e93)
    static let hidden = BubbleColor(hex: 0x6e6e74)
    static let unsorted = BubbleColor(hex: 0xb0b0b5)

    /// - Parameter number: Belongs to the collection for good, so that it keeps its color when others go.
    static func collection(_ number: Int) -> BubbleColor {
        collections[max(number, 0) % collections.count]
    }

    init(of collection: DesktopConfiguration) {
        self = .collection(collection.colorNumber ?? 0)
    }

    init(hex: UInt32) {
        self.hex = hex
    }

    var components: SIMD3<Float> {
        SIMD3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255
    }

    /// The same color with another hue.
    /// - Parameter angle: A part of the color circle, in radians.
    func turned(by angle: Float) -> SIMD3<Float> {
        let color = components, gray = color.sum() / 3
        // At right angles to both the gray axis and the color.
        let side = (SIMD3(color.z, color.x, color.y) - SIMD3(color.y, color.z, color.x)) / Float(3).squareRoot()
        let turned = color * cos(angle) + side * sin(angle) + gray * (1 - cos(angle))
        return turned.clamped(lowerBound: .zero, upperBound: .one)
    }
}
