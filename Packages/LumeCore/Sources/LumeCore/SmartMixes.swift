import Foundation

public enum SmartPlaylist: String, CaseIterable, Sendable, Identifiable {
    case topWeek, topMonth, topYear, recentlyAdded, forgotten, favoriteArtists, oftenSkipped
    public var id: String { rawValue }

    public func tracks(_ tracks: [TrackFacts], records: [PlayRecord], now: Date, calendar: Calendar, limit: Int = 100) -> [UUID] {
        switch self {
        case .topWeek, .topMonth, .topYear:
            let period: StatsPeriod = self == .topWeek ? .week : (self == .topMonth ? .month : .year)
            let map = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return ListeningStats.compute(records: records, tracks: map, period: period, now: now, calendar: calendar)
                .topTracks.map(\.id).filter { map[$0] != nil }
        case .recentlyAdded:
            return tracks.sorted { $0.dateAdded > $1.dateAdded }.prefix(limit).map(\.id)
        case .forgotten:
            let cutoff = now.addingTimeInterval(-30 * 86400)
            return tracks.filter { ($0.lastPlayed ?? $0.dateAdded) < cutoff }
                .sorted { ($0.lastPlayed ?? $0.dateAdded) < ($1.lastPlayed ?? $1.dateAdded) }
                .prefix(limit).map(\.id)
        case .favoriteArtists:
            var score: [String: Int] = [:]
            for t in tracks where !t.artist.isEmpty { score[t.artist, default: 0] += t.playCount + (t.isFavorite ? 5 : 0) }
            let best = Set(score.filter { $0.value > 0 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(5).map(\.key))
            return tracks.filter { best.contains($0.artist) }.sorted { $0.playCount > $1.playCount }.prefix(limit).map(\.id)
        case .oftenSkipped:
            return tracks.filter { $0.skipCount >= 2 && $0.skipCount > $0.playCount / 2 }
                .sorted { $0.skipCount > $1.skipCount }.prefix(limit).map(\.id)
        }
    }
}

/// Mood mixes rely only on the genre tag the file carries.
public enum Mood: String, CaseIterable, Sendable, Identifiable {
    case energy, chill, focus, night
    public var id: String { rawValue }

    private var keywords: [String] {
        switch self {
        case .energy: return ["rock", "metal", "phonk", "dance", "house", "techno", "drum", "punk", "hardstyle", "trap"]
        case .chill: return ["chill", "lofi", "lo-fi", "ambient", "acoustic", "soul", "reggae", "r&b", "indie", "folk"]
        case .focus: return ["classical", "instrumental", "ambient", "soundtrack", "piano", "score", "lofi", "lo-fi"]
        case .night: return ["jazz", "blues", "synthwave", "trip", "downtempo", "soul", "ambient"]
        }
    }

    public func matches(genre: String) -> Bool {
        let g = genre.lowercased()
        return keywords.contains { g.contains($0) }
    }

    public func tracks(_ tracks: [TrackFacts], limit: Int = 50) -> [UUID] {
        tracks.filter { matches(genre: $0.genre) }.prefix(limit).map(\.id)
    }
}

public enum Recommendations {
    /// A mix weighted towards favourites and often-played tracks, stable for one day.
    public static func dailyMix(_ tracks: [TrackFacts], day: Int, limit: Int = 30) -> [UUID] {
        var generator = SeededGenerator(seed: UInt64(bitPattern: Int64(day)))
        let scored = tracks.map { t -> (Double, UUID) in
            let weight = 1.0 + Double(min(t.playCount, 20)) * 0.3 + (t.isFavorite ? 3 : 0) - Double(min(t.skipCount, 10)) * 0.2
            let u = Double.random(in: 0.0001...1, using: &generator)
            // Weighted sampling without replacement (Efraimidis-Spirakis).
            return (pow(u, 1 / max(weight, 0.1)), t.id)
        }
        return scored.sorted { $0.0 > $1.0 }.prefix(limit).map(\.1)
    }
}

public struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    public init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
