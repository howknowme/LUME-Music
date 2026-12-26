import Foundation

/// Folds text so that Cyrillic, Latin, Romanian and accented spellings can match each other.
public enum TextFolding {
    private static let cyrillic: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e", "ж": "zh", "з": "z",
        "и": "i", "й": "i", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r",
        "с": "s", "т": "t", "у": "u", "ф": "f", "х": "h", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "sch",
        "ъ": "", "ы": "i", "ь": "", "э": "e", "ю": "yu", "я": "ya", "і": "i", "ї": "i", "є": "e",
    ]

    /// Lowercases, removes diacritics and transliterates Cyrillic to Latin.
    public static func fold(_ text: String) -> String {
        var out = ""
        for ch in text.lowercased() {
            if let mapped = cyrillic[ch] {
                out += mapped
                continue
            }
            for scalar in String(ch).decomposedStringWithCanonicalMapping.unicodeScalars {
                if scalar.properties.generalCategory == .nonspacingMark { continue }
                if scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
                    out.unicodeScalars.append(scalar)
                } else if out.last != " " {
                    out += " "
                }
            }
        }
        // Common spelling variants of the same sound.
        return out.replacingOccurrences(of: "kh", with: "h")
            .replacingOccurrences(of: "j", with: "y")
            .trimmingCharacters(in: .whitespaces)
    }
}

/// An in-memory index; building is O(n), a query over 10 000 tracks stays in milliseconds.
public struct SearchIndex: Sendable {
    public struct Document: Sendable {
        public let id: UUID
        public let fields: [String]
        public init(id: UUID, fields: [String]) {
            self.id = id
            self.fields = fields
        }
    }

    private struct Entry: Sendable {
        let id: UUID
        /// Folded words with the weight of the field they came from (first field weighs most).
        let words: [(word: [Unicode.Scalar], field: Int)]
        let joined: [String]
    }

    private let entries: [Entry]

    public init(_ documents: [Document]) {
        entries = documents.map { doc in
            let folded = doc.fields.map(TextFolding.fold)
            var words: [(word: [Unicode.Scalar], field: Int)] = []
            for (i, field) in folded.enumerated() {
                for w in field.split(separator: " ") { words.append((Array(w.unicodeScalars), i)) }
            }
            return Entry(id: doc.id, words: words, joined: folded)
        }
    }

    public func search(_ query: String, limit: Int = 100) -> [UUID] {
        let folded = TextFolding.fold(query)
        let tokens = folded.split(separator: " ").map { Array($0.unicodeScalars) }
        guard !tokens.isEmpty else { return [] }
        var scored: [(score: Int, order: Int, id: UUID)] = []
        for (order, entry) in entries.enumerated() {
            var total = 0
            var matched = true
            for token in tokens {
                var best = 0
                for (word, field) in entry.words {
                    let quality = Self.match(token, word)
                    if quality > 0 { best = max(best, quality * 10 - field) }
                }
                if best == 0 { matched = false; break }
                total += best
            }
            guard matched else { continue }
            for (i, field) in entry.joined.enumerated() where field.hasPrefix(folded) {
                total += 30 - i
                break
            }
            scored.append((total, order, entry.id))
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }
        return scored.prefix(limit).map(\.id)
    }

    /// 4 exact, 3 prefix, 2 substring, 1 typo, 0 none.
    static func match(_ token: [Unicode.Scalar], _ word: [Unicode.Scalar]) -> Int {
        if token == word { return 4 }
        if word.count > token.count && word.starts(with: token) { return 3 }
        if token.count >= 3 && word.count > token.count {
            for start in 1...(word.count - token.count) where word[start..<start + token.count].elementsEqual(token) { return 2 }
        }
        guard token.count >= 4 else { return 0 }
        let allowed = token.count >= 8 ? 2 : 1
        // Compare with the whole word and with a prefix of similar length (typing in progress).
        if abs(word.count - token.count) <= allowed && distance(token, word, limit: allowed) <= allowed { return 1 }
        if word.count > token.count && distance(token, Array(word.prefix(token.count)), limit: allowed) <= allowed { return 1 }
        return 0
    }

    /// Damerau-Levenshtein distance, stopping once it must exceed `limit`.
    static func distance(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar], limit: Int) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var two = [Int](repeating: 0, count: b.count + 1)
        var prev = Array(0...b.count)
        var cur = prev
        for i in 1...a.count {
            cur[0] = i
            var rowMin = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                var v = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
                if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] { v = min(v, two[j - 2] + 1) }
                cur[j] = v
                rowMin = min(rowMin, v)
            }
            if rowMin > limit { return limit + 1 }
            two = prev
            prev = cur
        }
        return prev[b.count]
    }
}
