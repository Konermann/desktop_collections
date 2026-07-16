import Foundation

enum SecureLocalStorage {
    static let directoryPermissions = 0o700
    static let filePermissions = 0o600

    static func prepareDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: directoryPermissions]
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: directoryPermissions],
            ofItemAtPath: url.path
        )
    }

    static func write(_ data: Data, to url: URL) throws {
        try prepareDirectory(url.deletingLastPathComponent())
        try data.write(to: url, options: .atomic)
        try hardenFile(at: url)
    }

    static func append(_ data: Data, to url: URL, maximumBytes: UInt64) throws {
        try prepareDirectory(url.deletingLastPathComponent())

        let fileManager = FileManager.default
        let byteLimit = Int(min(maximumBytes, UInt64(Int.max)))
        guard byteLimit > 0 else {
            try write(Data(), to: url)
            return
        }
        let retainedData = data.count > byteLimit ? Data(data.suffix(byteLimit)) : data
        let existingSize = try fileSize(at: url)
        if existingSize + UInt64(retainedData.count) > maximumBytes {
            let marker = Data("[Earlier log entries were discarded to limit file size.]\n".utf8)
            let markerLimit = max(0, byteLimit - retainedData.count)
            try write(Data(marker.prefix(markerLimit)), to: url)
        }

        if fileManager.fileExists(atPath: url.path) {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: retainedData)
            try hardenFile(at: url)
        } else {
            try write(retainedData, to: url)
        }
    }

    static func hardenFile(at url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return
        }
        try FileManager.default.setAttributes(
            [.posixPermissions: filePermissions],
            ofItemAtPath: url.path
        )
    }

    private static func fileSize(at url: URL) throws -> UInt64 {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return 0
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.size] as? NSNumber)?.uint64Value ?? 0
    }
}
