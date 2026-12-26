import Foundation

public struct M3UEntry: Equatable, Sendable {
    public var path: String
    public var title: String?
    public var duration: Double?
    public init(path: String, title: String? = nil, duration: Double? = nil) {
        self.path = path
        self.title = title
        self.duration = duration
    }
    public var fileName: String {
        let p = path.replacingOccurrences(of: "\\", with: "/")
        let name = p.split(separator: "/").last.map(String.init) ?? p
        return name.removingPercentEncoding ?? name
    }
}

public enum M3U {
    public static func parse(_ text: String) -> [M3UEntry] {
        var result: [M3UEntry] = []
        var title: String?
        var duration: Double?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            if line.hasPrefix("#EXTINF:") {
                let body = line.dropFirst(8)
                if let comma = body.firstIndex(of: ",") {
                    duration = Double(body[..<comma].split(separator: " ").first ?? "")
                    title = String(body[body.index(after: comma)...])
                }
            } else if !line.isEmpty && !line.hasPrefix("#") {
                result.append(M3UEntry(path: line, title: title, duration: duration))
                title = nil
                duration = nil
            }
        }
        return result
    }

    public static func write(_ entries: [M3UEntry]) -> String {
        var out = "#EXTM3U\n"
        for e in entries {
            let title = (e.title ?? e.fileName).replacingOccurrences(of: "\n", with: " ")
            out += "#EXTINF:\(Int((e.duration ?? -1).rounded())),\(title)\n\(e.path)\n"
        }
        return out
    }
}
