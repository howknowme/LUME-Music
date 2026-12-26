import Foundation

/// Turns untrusted names (uploads, archives, playlists) into safe local file names.
public enum PathSafety {
    /// Returns a single safe path component, or nil when nothing usable remains.
    public static func safeFileName(_ raw: String, maxBytes: Int = 200) -> String? {
        let last = raw.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? ""
        var cleaned = String(String.UnicodeScalarView(last.unicodeScalars.filter {
            $0.value >= 32 && $0.value != 127 && !":*?\"<>|".unicodeScalars.contains($0)
        }))
        cleaned = cleaned.trimmingCharacters(in: .whitespaces)
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        guard !cleaned.isEmpty else { return nil }
        if cleaned.utf8.count > maxBytes {
            let ext = (cleaned as NSString).pathExtension
            var stem = (cleaned as NSString).deletingPathExtension
            while stem.utf8.count + ext.utf8.count + 1 > maxBytes && !stem.isEmpty { stem.removeLast() }
            cleaned = ext.isEmpty ? stem : stem + "." + ext
        }
        return cleaned
    }

    /// Sanitised relative path that can never escape its root. Nil for traversal attempts.
    public static func safeRelativePath(_ raw: String) -> String? {
        let parts = raw.replacingOccurrences(of: "\\", with: "/").split(separator: "/").map(String.init)
        guard !parts.isEmpty, !parts.contains(".."), !raw.hasPrefix("/") else { return nil }
        let safe = parts.filter { $0 != "." }.compactMap { safeFileName($0) }
        return safe.isEmpty ? nil : safe.joined(separator: "/")
    }

    /// "Song.mp3" -> "Song 2.mp3" until `exists` returns false.
    public static func uniqueName(_ name: String, exists: (String) -> Bool) -> String {
        guard exists(name) else { return name }
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var index = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            if !exists(candidate) { return candidate }
            index += 1
        }
    }
}
