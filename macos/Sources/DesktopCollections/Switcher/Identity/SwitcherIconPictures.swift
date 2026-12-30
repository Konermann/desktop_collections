import AppKit
import IOSurface

/// App icons as pictures that are ready to be shown, in a few sizes.
///
/// macOS can need 100 ms for a large icon that it has never drawn before. So the switcher never waits for one: it
/// shows the best picture that it has, and gets the right one from the background a moment later.
final class SwitcherIconPictures {
    static let shared = SwitcherIconPictures()
    /// For the small switcher in the settings, where each pixel counts.
    static let small = SwitcherIconPictures(isExact: true, memoryLimit: 4 << 20)

    /// In pixels. The graphics card makes a picture a little smaller without a visible difference.
    private static let sizes = [48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 448, 512, 640, 768, 1024]
    /// An icon of this size is ready in less than a millisecond.
    private static let quickSize = 128

    private struct Key: Hashable {
        let icon: NSImage
        let size: Int
        let isDark: Bool

        func hash(into hasher: inout Hasher) {
            hasher.combine(ObjectIdentifier(icon))
            hasher.combine(size)
            hasher.combine(isDark)
        }

        static func == (one: Key, other: Key) -> Bool {
            one.icon === other.icon && one.size == other.size && one.isDark == other.isDark
        }
    }

    /// Whether each size gets a picture of its own.
    private let isExact: Bool
    private let memoryLimit: Int
    private let pictures: PictureCache<Key>
    private var waiting: [Key: [(IOSurface) -> Void]] = [:]
    private let queue = OperationQueue()
    /// The sizes that were shown last, the newest at the end.
    private var recentSizes: [Int] = []

    init(isExact: Bool = false, memoryLimit: Int = 32 << 20) {
        self.isExact = isExact
        self.memoryLimit = memoryLimit
        pictures = PictureCache(limit: memoryLimit)
        queue.name = "io.github.konermann.desktopcollections.icon-pictures"
        queue.maxConcurrentOperationCount = 4
    }

    /// Only for the main thread.
    /// - Parameter whenReady: Gets the right size later if it is not there yet.
    func picture(
        of icon: NSImage,
        pixels: CGFloat,
        isDark: Bool,
        whenReady: @escaping (IOSurface) -> Void
    ) -> IOSurface? {
        let size = pictureSize(for: Int(pixels.rounded()))
        if recentSizes.last != size {
            recentSizes.removeAll { $0 == size }
            recentSizes = recentSizes.suffix(3) + [size]
        }
        let key = Key(icon: icon, size: size, isDark: isDark)
        if let picture = pictures[key] {
            return picture
        }
        let similar = similarPicture(key)
        if similar == nil, size <= Self.quickSize {
            return keep(Self.draw(icon, key), for: key)
        }
        load(key, whenReady)
        if let similar {
            return similar
        }
        let quickKey = Key(icon: icon, size: Self.quickSize, isDark: isDark)
        return keep(Self.draw(icon, quickKey), for: quickKey)
    }

    private func pictureSize(for pixels: Int) -> Int {
        isExact ? max(pixels, 1) : Self.sizes.first { $0 >= pixels } ?? Self.sizes[Self.sizes.count - 1]
    }

    /// Prepares pictures before somebody needs them, the most important ones first.
    func prepare(iconsAtPaths paths: [String], isDark: Bool) {
        let sizes = recentSizes.isEmpty ? [Self.quickSize] : recentSizes
        // More of them would push each other out again.
        let limit = memoryLimit / 2 / sizes.map { $0 * $0 * 4 }.reduce(0, +)
        var known: Set<String> = []
        let paths = paths.filter { known.insert($0).inserted }.prefix(limit)
        queue.addOperation(BlockOperation(qualityOfService: .utility) { [weak self] in
            for path in paths {
                guard let self, let icon = SwitcherIconCache.shared.icon(forFilePath: path) else {
                    continue
                }
                let missing = sizes.map { Key(icon: icon, size: $0, isDark: isDark) }
                    .filter { !self.pictures.contains($0) }
                // The main thread may be using the icon from the cache.
                if !missing.isEmpty, let ownIcon = SwitcherIconCache.loadIcon(forFilePath: path) {
                    missing.forEach { self.keep(Self.draw(ownIcon, $0), for: $0) }
                }
            }
        })
    }

    func rest(except shown: Set<ObjectIdentifier>) {
        pictures.rest(except: shown)
    }

    func clear() {
        pictures.removeAll()
    }

    /// Rather a larger one than a smaller one.
    private func similarPicture(_ key: Key) -> IOSurface? {
        let larger = Self.sizes.filter { $0 > key.size }
        let smaller = Self.sizes.filter { $0 < key.size }.reversed()
        for size in larger + smaller {
            if let picture = pictures[Key(icon: key.icon, size: size, isDark: key.isDark)] {
                return picture
            }
        }
        return nil
    }

    private func load(_ key: Key, _ whenReady: @escaping (IOSurface) -> Void) {
        waiting[key, default: []].append(whenReady)
        guard waiting[key]?.count == 1, let ownIcon = key.icon.copy() as? NSImage else {
            return
        }
        queue.addOperation(BlockOperation(qualityOfService: .userInitiated) { [weak self] in
            let picture = Self.draw(ownIcon, key)
            DispatchQueue.main.async {
                let receivers = self?.waiting.removeValue(forKey: key) ?? []
                if let picture = self?.keep(picture, for: key) {
                    receivers.forEach { $0(picture) }
                }
            }
        })
    }

    @discardableResult
    private func keep(_ picture: IOSurface?, for key: Key) -> IOSurface? {
        if let picture {
            pictures[key] = picture
        }
        return picture
    }

    private static func draw(_ icon: NSImage, _ key: Key) -> IOSurface? {
        SharedPicture.draw(pixelsWide: key.size, pixelsHigh: key.size) { context in
            context.interpolationQuality = .high
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            // Icons can look different in dark mode.
            NSAppearance(named: key.isDark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                icon.draw(in: NSRect(x: 0, y: 0, width: key.size, height: key.size))
            }
        }
    }
}

private extension BlockOperation {
    convenience init(qualityOfService: QualityOfService, _ work: @escaping () -> Void) {
        self.init(block: work)
        self.qualityOfService = qualityOfService
    }
}
