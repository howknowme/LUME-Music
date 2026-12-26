import Foundation

/// Where a pasted link leads. Only places that hand out the file itself are supported.
public enum LinkSource: Equatable, Sendable {
    /// A file, or a page that lists files; the response tells which.
    case web(URL)
    case archive(item: String)
    case yandexDisk(URL)
    /// A service that does not let other apps take its music.
    case closed(service: String)
    case invalid

    private static let closedServices: [(domain: String, name: String)] = [
        ("youtube.com", "YouTube"), ("youtu.be", "YouTube"), ("spotify.com", "Spotify"), ("spotify.link", "Spotify"),
        ("music.apple.com", "Apple Music"), ("music.yandex.ru", "Яндекс Музыка"), ("music.yandex.com", "Яндекс Музыка"),
        ("music.yandex.by", "Яндекс Музыка"), ("music.yandex.kz", "Яндекс Музыка"), ("vk.com", "VK"), ("vk.ru", "VK"),
        ("soundcloud.com", "SoundCloud"), ("deezer.com", "Deezer"), ("deezer.page.link", "Deezer"), ("tidal.com", "TIDAL"),
        ("tiktok.com", "TikTok"), ("instagram.com", "Instagram"), ("zvuk.com", "Звук"), ("music.amazon.com", "Amazon Music"),
    ]

    public static func classify(_ text: String) -> LinkSource {
        var string = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !string.isEmpty, !string.contains(where: \.isWhitespace) else { return .invalid }
        if !string.contains("://") { string = "https://" + string }
        guard var parts = URLComponents(string: string), let host = parts.host?.lowercased(), host.contains("."),
              parts.scheme == "https" || parts.scheme == "http" else { return .invalid }
        // iOS only loads encrypted links.
        parts.scheme = "https"
        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if let closed = closedServices.first(where: { on($0.domain) }) { return .closed(service: closed.name) }

        guard let url = parts.url else { return .invalid }
        let path = url.path.split(separator: "/").map(String.init)
        if on("archive.org"), path.count >= 2, path[0] == "details" || path[0] == "embed" || (path[0] == "download" && path.count == 2) {
            return .archive(item: path[1])
        }
        if on("yadi.sk") || host.hasPrefix("disk.yandex.") || host.hasPrefix("disk.360.yandex.") { return .yandexDisk(url) }
        if on("dropbox.com") {
            var query = (parts.queryItems ?? []).filter { $0.name != "dl" }
            query.append(URLQueryItem(name: "dl", value: "1"))
            parts.queryItems = query
            return parts.url.map(LinkSource.web) ?? .invalid
        }
        if host == "drive.google.com" {
            let marker = path.firstIndex(of: "d").map { $0 + 1 }
            let id = marker.flatMap { $0 < path.count ? path[$0] : nil } ?? parts.queryItems?.first { $0.name == "id" }?.value
            if let id, let direct = URL(string: "https://drive.usercontent.google.com/download?export=download&confirm=t&id=" + id) {
                return .web(direct)
            }
        }
        if host == "github.com", path.count > 4, path[2] == "blob" {
            parts.host = "raw.githubusercontent.com"
            parts.percentEncodedPath = "/" + parts.percentEncodedPath.split(separator: "/").enumerated()
                .filter { $0.offset != 2 }.map { String($0.element) }.joined(separator: "/")
            return parts.url.map(LinkSource.web) ?? .invalid
        }
        return .web(url)
    }
}

/// A file that a link offers.
public struct RemoteFile: Equatable, Sendable, Identifiable {
    public var name: String
    public var url: URL
    public var size: Int64?
    public var id: String { url.absoluteString }

    public init(name: String, url: URL, size: Int64? = nil) {
        self.name = name
        self.url = url
        self.size = size
    }
}

public enum LinkParser {
    private static let limit = 500

    private static func isAudio(_ name: String) -> Bool {
        AudioFormat.supportedExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    private static func isWanted(_ name: String) -> Bool { isAudio(name) || (name as NSString).pathExtension.lowercased() == "zip" }

    // MARK: Internet Archive

    private struct ArchiveItem: Decodable {
        struct File: Decodable {
            let name: String
            let size: String?
            let isPrivate: String?
            enum CodingKeys: String, CodingKey {
                case name, size
                case isPrivate = "private"
            }
        }
        let files: [File]?
    }

    /// The audio of an item, one file per recording: the archive keeps each in several formats.
    public static func archiveFiles(metadata: Data, item: String) -> [RemoteFile] {
        guard let decoded = try? JSONDecoder().decode(ArchiveItem.self, from: metadata),
              let base = URL(string: "https://archive.org/download") else { return [] }
        let preference = ["flac", "m4a", "mp3", "ogg", "opus", "wav", "aif", "aiff"]
        func rank(_ name: String) -> Int {
            let lower = name.lowercased()
            let format = preference.firstIndex(of: (lower as NSString).pathExtension) ?? preference.count
            return lower.contains("_64kb") ? format + 100 : format
        }
        var best: [String: ArchiveItem.File] = [:]
        for file in decoded.files ?? [] where file.isPrivate != "true" && isAudio(file.name) {
            var stem = (file.name as NSString).deletingPathExtension
            for suffix in ["_vbr", "_64kb", "_128kb"] where stem.lowercased().hasSuffix(suffix) { stem.removeLast(suffix.count) }
            if let current = best[stem], rank(current.name) <= rank(file.name) { continue }
            best[stem] = file
        }
        return best.values.sorted { $0.name.compare($1.name, options: .numeric) == .orderedAscending }.prefix(limit).map { file in
            RemoteFile(name: (file.name as NSString).lastPathComponent,
                       url: base.appendingPathComponent(item).appendingPathComponent(file.name),
                       size: file.size.flatMap { Int64($0) })
        }
    }

    // MARK: Yandex Disk

    private struct DiskResource: Decodable {
        struct Children: Decodable { let items: [DiskResource] }
        let name: String
        let type: String
        let file: String?
        let size: Int64?
        let _embedded: Children?
    }

    /// A shared file, or the audio files at the top of a shared folder.
    public static func yandexFiles(_ data: Data) -> [RemoteFile] {
        guard let root = try? JSONDecoder().decode(DiskResource.self, from: data) else { return [] }
        let entries = root.type == "dir" ? root._embedded?.items ?? [] : [root]
        return entries.compactMap { entry in
            guard entry.type == "file", isWanted(entry.name), let link = entry.file, let url = URL(string: link) else { return nil }
            return RemoteFile(name: entry.name, url: url, size: entry.size)
        }
    }

    // MARK: Pages and podcast feeds

    /// Links to audio that a page or feed publishes openly. Players that stream from scripts are left alone.
    public static func files(inPage text: String, base: URL) -> [RemoteFile] {
        var found: [RemoteFile] = []
        var seen = Set<String>()
        // A feed names each episode; its file names often do not.
        let isFeed = text.contains("<enclosure")
        let blocks = isFeed ? text.components(separatedBy: "<item") : [text]
        for block in blocks {
            let title = isFeed ? firstMatch("<title>(?:<!\\[CDATA\\[)?(.*?)(?:\\]\\]>)?</title>", in: block).map(unescape) : nil
            for raw in matches("(?:href|src|url|content)\\s*=\\s*[\"']([^\"'<>]+)[\"']", in: block) {
                guard var url = URL(string: unescape(raw), relativeTo: base)?.absoluteURL,
                      url.scheme == "https" || url.scheme == "http", isWanted(url.lastPathComponent) else { continue }
                if url.scheme == "http", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                    parts.scheme = "https"
                    url = parts.url ?? url
                }
                guard seen.insert(url.absoluteString).inserted else { continue }
                var name = url.lastPathComponent
                if let title, !title.isEmpty { name = title + "." + url.pathExtension }
                found.append(RemoteFile(name: name, url: url))
                if found.count == limit { return found }
            }
        }
        return found
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? { matches(pattern, in: text).first }

    private static func unescape(_ text: String) -> String {
        [("&quot;", "\""), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")]
            .reduce(text.trimmingCharacters(in: .whitespacesAndNewlines)) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}
