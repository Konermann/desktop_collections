import Foundation

/// Remembers for a year which app was opened in which hour and collection, and which one was in front before. The page
/// Activity draws its pictures from it.
///
/// Each line is an `ActivityEvent`. A new one goes to the end of the file, so that nothing else has to be read or
/// written while the app runs. Only the ledger uses this, always on its queue.
final class ActivityJournal {
    static let hoursToKeep = 366 * 24
    /// Far more than anybody opens in a year. It only stops a file that grows for another reason.
    static let maximumLines = 200_000

    let url: URL
    /// The day of the last look for lines that are too old.
    private var checkedDay: Int?

    init(url: URL) {
        self.url = url
    }

    func append(_ event: ActivityEvent) {
        if checkedDay != event.day {
            checkedDay = event.day
            removeOldEvents(now: event.hour)
        }
        do {
            let line = Data((event.line + "\n").utf8)
            guard FileManager.default.fileExists(atPath: url.path) else {
                try SecureLocalStorage.write(line, to: url)
                return
            }
            let file = try FileHandle(forUpdating: url)
            defer { try? file.close() }
            let end = try file.seekToEnd()
            if end > 0 {
                try file.seek(toOffset: end - 1)
                // The last line can be incomplete, for example after a power cut.
                if try file.read(upToCount: 1) != Data("\n".utf8) {
                    try file.write(contentsOf: Data("\n".utf8))
                }
            }
            try file.write(contentsOf: line)
        } catch {
            report(error)
        }
    }

    /// Something older than a year was written while the clock was wrong.
    func events(now: Int = ActivityEvent.hour(of: Date())) -> [ActivityEvent] {
        (read()?.events ?? []).filter { $0.hour >= now - Self.hoursToKeep }
    }

    /// Changes all events. Without a result, an event goes away.
    func change(_ change: (ActivityEvent) -> ActivityEvent?) {
        guard let content = read() else {
            return
        }
        let events = Array(content.events.compactMap(change).suffix(Self.maximumLines))
        guard events != content.events else {
            return
        }
        do {
            if content.hasDamagedLines {
                try SecureLocalStorage.copyDamagedFile(at: url)
            }
            let text = events.map { $0.line + "\n" }.joined()
            try SecureLocalStorage.write(Data(text.utf8), to: url)
        } catch {
            report(error)
        }
    }

    func clear() {
        checkedDay = nil
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            try SecureLocalStorage.removeDamagedCopy(of: url)
        } catch {
            report(error)
        }
    }

    private func removeOldEvents(now: Int) {
        let oldest = now - Self.hoursToKeep
        guard let file = try? FileHandle(forReadingFrom: url) else {
            return
        }
        defer { try? file.close() }
        let start = (try? file.read(upToCount: 200)) ?? Data()
        let size = (try? file.seekToEnd()) ?? 0
        let first = start.withUnsafeBytes { bytes in
            bytes.bindMemory(to: UInt8.self).split(separator: UInt8(ascii: "\n")).first.flatMap(ActivityEvent.init(line:))
        }
        if first.map({ $0.hour < oldest }) ?? true || size > Self.maximumLines * 64 {
            change { $0.hour >= oldest ? $0 : nil }
        }
    }

    private func read() -> (events: [ActivityEvent], hasDamagedLines: Bool)? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        do {
            let data = try Data(contentsOf: url)
            return data.withUnsafeBytes { bytes in
                var events: [ActivityEvent] = []
                events.reserveCapacity(bytes.count / 50)
                var hasDamagedLines = false
                for line in bytes.bindMemory(to: UInt8.self).split(separator: UInt8(ascii: "\n")) {
                    if let event = ActivityEvent(line: line) {
                        events.append(event)
                    } else {
                        hasDamagedLines = true
                    }
                }
                return (events, hasDamagedLines)
            }
        } catch {
            report(error)
            return nil
        }
    }

    private func report(_ error: Error) {
        desktopCollectionsDebugLog("could not use the activity journal error=\(error.localizedDescription)", category: "Storage")
    }
}
