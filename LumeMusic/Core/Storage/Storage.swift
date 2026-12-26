import Foundation

/// File locations. Music lives in Application Support: it survives updates and is never purged by iOS.
enum Storage {
    static let root: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return make(base.appendingPathComponent("Lume", isDirectory: true))
    }()
    static let music: URL = make(root.appendingPathComponent("Music", isDirectory: true))
    static let artwork: URL = make(root.appendingPathComponent("Artwork", isDirectory: true))
    static let caches: URL = make(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Lume", isDirectory: true))
    static var decoded: URL { make(caches.appendingPathComponent("Decoded", isDirectory: true)) }
    static var thumbnails: URL { make(caches.appendingPathComponent("Thumbnails", isDirectory: true)) }
    static var waveforms: URL { make(caches.appendingPathComponent("Waveforms", isDirectory: true)) }
    static var staging: URL { make(FileManager.default.temporaryDirectory.appendingPathComponent("Staging", isDirectory: true)) }

    private static func make(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func size(of directory: URL) -> Int64 {
        guard let items = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in items {
            total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        return total
    }

    static var freeSpace: Int64 {
        let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    /// Removes only regenerable data.
    static func clearCache() {
        try? FileManager.default.removeItem(at: decoded)
        try? FileManager.default.removeItem(at: thumbnails)
        try? FileManager.default.removeItem(at: waveforms)
        try? FileManager.default.removeItem(at: staging)
    }

    static func format(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
