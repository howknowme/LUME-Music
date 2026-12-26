import Foundation

public struct LyricLine: Equatable, Sendable {
    public let time: Double?
    public let text: String
    public init(time: Double?, text: String) {
        self.time = time
        self.text = text
    }
}

/// LRC (synchronised) and plain-text lyrics.
public struct Lyrics: Equatable, Sendable {
    public let lines: [LyricLine]
    public var isSynced: Bool { lines.contains { $0.time != nil } }

    public init(parsing raw: String) {
        var synced: [(Double, Int, String)] = []
        var plain: [String] = []
        var offset = 0.0
        let normalised = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for (order, line) in normalised.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            var rest = Substring(line.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}"))))
            var times: [Double] = []
            var isMetadata = false
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let body = rest[rest.index(after: rest.startIndex)..<close]
                if let t = Self.timestamp(body) {
                    times.append(t)
                } else if times.isEmpty, let colon = body.firstIndex(of: ":"),
                          ["ar", "ti", "al", "by", "offset", "length", "re", "ve", "au"].contains(body[..<colon].lowercased()) {
                    if body[..<colon].lowercased() == "offset" {
                        offset = (Double(body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)) ?? 0) / 1000
                    }
                    isMetadata = true
                } else {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            if times.isEmpty {
                if !isMetadata { plain.append(text) }
            } else {
                for t in times { synced.append((t, order, text)) }
            }
        }
        if synced.isEmpty {
            while plain.first?.isEmpty == true { plain.removeFirst() }
            while plain.last?.isEmpty == true { plain.removeLast() }
            lines = plain.map { LyricLine(time: nil, text: $0) }
        } else {
            synced.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
            lines = synced.map { LyricLine(time: max(0, $0.0 - offset), text: $0.2) }
        }
    }

    /// Index of the line being sung at `time`, or nil before the first one.
    public func activeIndex(at time: Double) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if (lines[mid].time ?? .infinity) <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    private static func timestamp(_ body: Substring) -> Double? {
        let parts = body.split(separator: ":")
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var total = 0.0
        for p in parts {
            guard let v = Double(p.replacingOccurrences(of: ",", with: ".")), v >= 0 else { return nil }
            total = total * 60 + v
        }
        return total
    }
}
