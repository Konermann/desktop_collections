import Foundation
import IOSurface

/// Pictures that somebody may need again, up to a limit.
///
/// Unlike `NSCache`, it can rest: then macOS may take the memory of the pictures that nobody sees. Until it needs that
/// memory for something else, they are still there. It does not count as memory of the app.
final class PictureCache<Key: Hashable> {
    private struct Entry {
        let picture: IOSurface
        var lastUse: Int
        var isResting = false
    }

    /// In bytes.
    private let limit: Int
    private let lock = NSLock()
    private var entries: [Key: Entry] = [:]
    private var size = 0
    private var uses = 0

    init(limit: Int) {
        self.limit = limit
    }

    subscript(key: Key) -> IOSurface? {
        get {
            lock.withLock {
                guard let entry = entries[key] else {
                    return nil
                }
                if entry.isResting, !entry.picture.wakeUp() {
                    remove(key)
                    return nil
                }
                uses += 1
                entries[key] = Entry(picture: entry.picture, lastUse: uses)
                return entry.picture
            }
        }
        set {
            lock.withLock {
                remove(key)
                if let newValue {
                    uses += 1
                    size += newValue.allocationSize
                    entries[key] = Entry(picture: newValue, lastUse: uses)
                    shrink()
                }
            }
        }
    }

    /// Does not wake the picture up.
    func contains(_ key: Key) -> Bool {
        lock.withLock { entries[key] != nil }
    }

    /// - Parameter shown: The pictures that must stay. Nobody may show another one without asking for it again.
    func rest(except shown: Set<ObjectIdentifier>) {
        lock.withLock {
            for (key, entry) in entries where !entry.isResting && !shown.contains(ObjectIdentifier(entry.picture)) {
                entry.picture.setPurgeable(.purgeableVolatile, oldState: nil)
                entries[key]?.isResting = true
            }
        }
    }

    func removeAll() {
        lock.withLock {
            entries.removeAll()
            size = 0
        }
    }

    private func remove(_ key: Key) {
        if let entry = entries.removeValue(forKey: key) {
            size -= entry.picture.allocationSize
        }
    }

    /// Forgets what nobody has used for the longest time.
    private func shrink() {
        guard size > limit else {
            return
        }
        for (key, _) in entries.sorted(by: { $0.value.lastUse < $1.value.lastUse }) {
            remove(key)
            if size <= limit * 3 / 4 {
                return
            }
        }
    }
}

private extension IOSurface {
    /// Returns false if macOS has taken the picture.
    func wakeUp() -> Bool {
        var state = IOSurfacePurgeabilityState.purgeableEmpty
        return setPurgeable([], oldState: &state) == KERN_SUCCESS && state != .purgeableEmpty
    }
}
