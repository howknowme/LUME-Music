import Foundation

/// Metadata the analytics need about one track.
public struct TrackFacts: Sendable, Equatable {
    public let id: UUID
    public var title: String
    public var artist: String
    public var album: String
    public var genre: String
    public var duration: Double
    public var dateAdded: Date
    public var isFavorite: Bool
    public var playCount: Int
    public var skipCount: Int
    public var lastPlayed: Date?

    public init(id: UUID, title: String, artist: String, album: String, genre: String, duration: Double,
                dateAdded: Date, isFavorite: Bool = false, playCount: Int = 0, skipCount: Int = 0, lastPlayed: Date? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.genre = genre
        self.duration = duration
        self.dateAdded = dateAdded
        self.isFavorite = isFavorite
        self.playCount = playCount
        self.skipCount = skipCount
        self.lastPlayed = lastPlayed
    }
}

/// One listening session of one track.
public struct PlayRecord: Sendable, Equatable {
    public let trackID: UUID
    public let date: Date
    public let seconds: Double
    /// True when enough was heard to count as a play.
    public let counted: Bool
    public init(trackID: UUID, date: Date, seconds: Double, counted: Bool) {
        self.trackID = trackID
        self.date = date
        self.seconds = seconds
        self.counted = counted
    }
}

public enum ListeningRules {
    /// A play counts after half the track or four minutes, whichever comes first.
    public static func countsAsPlay(listened: Double, duration: Double) -> Bool {
        listened >= min(max(duration * 0.5, 1), 240)
    }
    /// A skip is leaving within the first third (at most 30 s).
    public static func countsAsSkip(listened: Double, duration: Double) -> Bool {
        listened < min(duration / 3, 30)
    }
}

public enum StatsPeriod: String, CaseIterable, Sendable {
    case week, month, year, all

    public func start(from now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .week: return calendar.date(byAdding: .day, value: -6, to: today) ?? today
        case .month: return calendar.date(byAdding: .day, value: -29, to: today) ?? today
        case .year: return calendar.date(byAdding: .day, value: -364, to: today) ?? today
        case .all: return .distantPast
        }
    }
}

public struct RankedName: Sendable, Equatable {
    public let name: String
    public let plays: Int
    public let seconds: Double
}

public struct RankedTrack: Sendable, Equatable {
    public let id: UUID
    public let plays: Int
    public let seconds: Double
}

public struct ListeningStats: Sendable, Equatable {
    public var seconds: Double = 0
    public var plays: Int = 0
    public var topTracks: [RankedTrack] = []
    public var topArtists: [RankedName] = []
    public var topAlbums: [RankedName] = []
    public var topGenres: [RankedName] = []
    /// Seconds per weekday, Monday first.
    public var byWeekday: [Double] = Array(repeating: 0, count: 7)
    public var byHour: [Double] = Array(repeating: 0, count: 24)
    public var currentStreak: Int = 0
    public var longestStreak: Int = 0

    public var minutes: Int { Int(seconds / 60) }

    public static func compute(records: [PlayRecord], tracks: [UUID: TrackFacts], period: StatsPeriod,
                               now: Date, calendar: Calendar) -> ListeningStats {
        var s = ListeningStats()
        let start = period.start(from: now, calendar: calendar)
        var trackTotals: [UUID: (Int, Double)] = [:]
        var artists: [String: (Int, Double)] = [:]
        var albums: [String: (Int, Double)] = [:]
        var genres: [String: (Int, Double)] = [:]
        for r in records where r.date >= start && r.date <= now {
            s.seconds += r.seconds
            let play = r.counted ? 1 : 0
            s.plays += play
            s.byWeekday[(calendar.component(.weekday, from: r.date) + 5) % 7] += r.seconds
            s.byHour[calendar.component(.hour, from: r.date)] += r.seconds
            guard let t = tracks[r.trackID] else { continue }
            func add(_ dict: inout [String: (Int, Double)], _ key: String) {
                guard !key.isEmpty else { return }
                let old = dict[key] ?? (0, 0)
                dict[key] = (old.0 + play, old.1 + r.seconds)
            }
            let old = trackTotals[r.trackID] ?? (0, 0)
            trackTotals[r.trackID] = (old.0 + play, old.1 + r.seconds)
            add(&artists, t.artist)
            add(&albums, t.album)
            add(&genres, t.genre)
        }
        func rank(_ dict: [String: (Int, Double)]) -> [RankedName] {
            dict.map { RankedName(name: $0.key, plays: $0.value.0, seconds: $0.value.1) }
                .sorted { ($0.plays, $0.seconds, $1.name) > ($1.plays, $1.seconds, $0.name) }
                .prefix(20).map { $0 }
        }
        s.topArtists = rank(artists)
        s.topAlbums = rank(albums)
        s.topGenres = rank(genres)
        s.topTracks = trackTotals.filter { $0.value.0 > 0 }
            .map { RankedTrack(id: $0.key, plays: $0.value.0, seconds: $0.value.1) }
            .sorted { ($0.plays, $0.seconds, $1.id.uuidString) > ($1.plays, $1.seconds, $0.id.uuidString) }
            .prefix(50).map { $0 }
        (s.currentStreak, s.longestStreak) = streaks(dates: records.filter(\.counted).map(\.date), now: now, calendar: calendar)
        return s
    }

    static func streaks(dates: [Date], now: Date, calendar: Calendar) -> (current: Int, longest: Int) {
        let days = Set(dates.map { calendar.startOfDay(for: $0) }).sorted()
        guard !days.isEmpty else { return (0, 0) }
        var longest = 1, run = 1
        for i in days.indices.dropFirst() {
            run = calendar.dateComponents([.day], from: days[i - 1], to: days[i]).day == 1 ? run + 1 : 1
            longest = max(longest, run)
        }
        let gap = calendar.dateComponents([.day], from: days[days.count - 1], to: calendar.startOfDay(for: now)).day ?? 99
        return (gap <= 1 ? run : 0, longest)
    }
}
