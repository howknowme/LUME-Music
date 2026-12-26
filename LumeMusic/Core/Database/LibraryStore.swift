import Foundation
import LumeCore
import Observation
import SwiftData

struct NamedGroup: Identifiable, Hashable {
    let name: String
    let detail: String
    let trackIDs: [UUID]
    var id: String { name + "\u{1}" + detail }
}

/// The single source of truth for tracks, playlists and history.
@MainActor @Observable
final class LibraryStore {
    let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    private(set) var tracks: [Track] = []
    private(set) var playlists: [Playlist] = []
    private(set) var events: [PlayEvent] = []
    /// Bumped on every change so views recompute derived data.
    private(set) var revision = 0

    @ObservationIgnored private var byID: [UUID: Track] = [:]
    @ObservationIgnored private var cachedIndex: (revision: Int, index: SearchIndex)?
    @ObservationIgnored var onDelete: ((UUID) -> Void)?

    init(inMemory: Bool = false) {
        let schema = Schema([Track.self, Playlist.self, PlayEvent.self])
        do {
            container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, groupContainer: .none))
        } catch {
            // The database is never deleted automatically: keep it for recovery and use a new one.
            let fallback = ModelConfiguration("recovery", schema: schema, groupContainer: .none)
            container = try! ModelContainer(for: schema, configurations: fallback)
        }
        reload()
    }

    func reload() {
        tracks = (try? context.fetch(FetchDescriptor<Track>(sortBy: [SortDescriptor(\.title)]))) ?? []
        playlists = (try? context.fetch(FetchDescriptor<Playlist>(sortBy: [SortDescriptor(\.dateCreated)]))) ?? []
        events = (try? context.fetch(FetchDescriptor<PlayEvent>(sortBy: [SortDescriptor(\.date)]))) ?? []
        byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        revision += 1
    }

    /// Saves and publishes a change.
    func commit() {
        try? context.save()
        revision += 1
    }

    func track(_ id: UUID?) -> Track? { id.flatMap { byID[$0] } }
    func tracks(_ ids: [UUID]) -> [Track] { ids.compactMap { byID[$0] } }
    var contentHashes: Set<String> { Set(tracks.map(\.contentHash)) }
    var facts: [TrackFacts] { tracks.map(\.facts) }
    var records: [PlayRecord] { events.map(\.record) }

    // MARK: Derived collections

    var recentlyAdded: [Track] { tracks.sorted { $0.dateAdded > $1.dateAdded } }
    var recentlyPlayed: [Track] {
        tracks.filter { $0.lastPlayed != nil }.sorted { $0.lastPlayed! > $1.lastPlayed! }
    }
    var favorites: [Track] { tracks.filter(\.isFavorite) }
    var mostPlayed: [Track] { tracks.filter { $0.playCount > 0 }.sorted { $0.playCount > $1.playCount } }

    var albums: [NamedGroup] {
        group(tracks, key: { "\($0.displayAlbum)\u{1}\($0.displayArtist)" }, sort: { ($0.trackNumber, $0.title) < ($1.trackNumber, $1.title) })
    }
    var artists: [NamedGroup] { group(tracks, key: { $0.displayArtist }) }
    var genres: [NamedGroup] { group(tracks.filter { !$0.genre.isEmpty }, key: { $0.genre }) }
    var folders: [NamedGroup] { group(tracks.filter { !$0.folder.isEmpty }, key: { $0.folder }) }

    private func group(_ list: [Track], key: (Track) -> String,
                       sort: ((Track, Track) -> Bool)? = nil) -> [NamedGroup] {
        Dictionary(grouping: list, by: key).map { name, members in
            let parts = name.split(separator: "\u{1}", maxSplits: 1).map(String.init)
            let ordered = sort.map { members.sorted(by: $0) } ?? members
            return NamedGroup(name: parts.first ?? "", detail: parts.count > 1 ? parts[1] : "", trackIDs: ordered.map(\.id))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func search(_ query: String) -> [Track] {
        if cachedIndex?.revision != revision {
            cachedIndex = (revision, SearchIndex(tracks.map {
                SearchIndex.Document(id: $0.id, fields: [$0.title, $0.artist, $0.album, $0.genre, $0.originalName])
            }))
        }
        return tracks(cachedIndex!.index.search(query))
    }

    func smart(_ list: SmartPlaylist) -> [Track] {
        tracks(list.tracks(facts, records: records, now: .now, calendar: .current))
    }

    // MARK: Mutation

    func insert(_ new: [Track]) {
        for t in new { context.insert(t) }
        try? context.save()
        reload()
    }

    func delete(_ ids: [UUID]) {
        for t in tracks(ids) {
            try? FileManager.default.removeItem(at: t.url)
            try? FileManager.default.removeItem(at: Storage.decoded.appendingPathComponent(t.id.uuidString + ".caf"))
            onDelete?(t.id)
            context.delete(t)
        }
        let gone = Set(ids)
        for p in playlists { p.trackIDs.removeAll { gone.contains($0) } }
        try? context.save()
        reload()
    }

    func toggleFavorite(_ track: Track) {
        track.isFavorite.toggle()
        commit()
    }

    @discardableResult
    func createPlaylist(name: String, folder: String = "", trackIDs: [UUID] = []) -> Playlist {
        let playlist = Playlist(name: name, folder: folder, trackIDs: trackIDs)
        context.insert(playlist)
        try? context.save()
        reload()
        return playlist
    }

    func duplicate(_ playlist: Playlist) {
        let copy = createPlaylist(name: playlist.name + " 2", folder: playlist.folder, trackIDs: playlist.trackIDs)
        copy.details = playlist.details
        copy.artworkID = playlist.artworkID
        commit()
    }

    func delete(_ playlist: Playlist) {
        context.delete(playlist)
        try? context.save()
        reload()
    }

    func add(_ ids: [UUID], to playlist: Playlist) {
        playlist.trackIDs.append(contentsOf: ids.filter { !playlist.trackIDs.contains($0) })
        commit()
    }

    func record(trackID: UUID, seconds: Double, completed: Bool, collect: Bool) {
        guard let t = track(trackID), seconds > 1 else { return }
        let counted = completed || ListeningRules.countsAsPlay(listened: seconds, duration: t.duration)
        if collect {
            t.lastPlayed = .now
            if counted { t.playCount += 1 } else if ListeningRules.countsAsSkip(listened: seconds, duration: t.duration) { t.skipCount += 1 }
            let event = PlayEvent(trackID: trackID, date: .now, seconds: seconds, counted: counted)
            context.insert(event)
            events.append(event)
        }
        commit()
    }

    func clearHistory() {
        for e in events { context.delete(e) }
        for t in tracks {
            t.playCount = 0
            t.skipCount = 0
            t.lastPlayed = nil
        }
        try? context.save()
        reload()
    }

    // MARK: M3U and backup

    func exportM3U(_ playlist: Playlist) -> URL? {
        let entries = tracks(playlist.trackIDs).map {
            M3UEntry(path: $0.originalName, title: "\($0.displayArtist) - \($0.title)", duration: $0.duration)
        }
        let name = PathSafety.safeFileName(playlist.name) ?? "playlist"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".m3u8")
        do {
            try M3U.write(entries).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch { return nil }
    }

    @discardableResult
    func importM3U(text: String, name: String) -> Int {
        let byName = Dictionary(tracks.map { ($0.originalName.lowercased(), $0.id) }, uniquingKeysWith: { a, _ in a })
        let ids = M3U.parse(text).compactMap { byName[$0.fileName.lowercased()] }
        if !ids.isEmpty { createPlaylist(name: name, trackIDs: ids) }
        return ids.count
    }

    func makeBackup() -> URL? {
        let backup = LibraryBackup(
            tracks: tracks.map {
                .init(hash: $0.contentHash, title: $0.title, artist: $0.artist, album: $0.album, genre: $0.genre,
                      favorite: $0.isFavorite, plays: $0.playCount, skips: $0.skipCount, lyrics: $0.lyrics, originalName: $0.originalName)
            },
            playlists: playlists.map { p in
                .init(name: p.name, details: p.details, folder: p.folder, pinned: p.isPinned, hashes: tracks(p.trackIDs).map(\.contentHash))
            })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LUME-backup.json")
        do {
            try encoder.encode(backup).write(to: url, options: .atomic)
            return url
        } catch { return nil }
    }

    /// Restores edits, favourites and playlists onto tracks with identical file contents.
    func restore(from data: Data) -> Int {
        guard let backup = try? JSONDecoder().decode(LibraryBackup.self, from: data) else { return 0 }
        let map = Dictionary(tracks.map { ($0.contentHash, $0) }, uniquingKeysWith: { a, _ in a })
        var matched = 0
        for item in backup.tracks {
            guard let t = map[item.hash] else { continue }
            matched += 1
            t.title = item.title
            t.artist = item.artist
            t.album = item.album
            t.genre = item.genre
            t.isFavorite = item.favorite
            t.playCount = max(t.playCount, item.plays)
            t.skipCount = max(t.skipCount, item.skips)
            t.lyrics = item.lyrics ?? t.lyrics
        }
        for p in backup.playlists where !playlists.contains(where: { $0.name == p.name }) {
            let created = createPlaylist(name: p.name, folder: p.folder, trackIDs: p.hashes.compactMap { map[$0]?.id })
            created.details = p.details
            created.isPinned = p.pinned
        }
        commit()
        return matched
    }
}

struct LibraryBackup: Codable {
    struct Item: Codable {
        var hash, title, artist, album, genre: String
        var favorite: Bool
        var plays, skips: Int
        var lyrics: String?
        var originalName: String
    }
    struct List: Codable {
        var name, details, folder: String
        var pinned: Bool
        var hashes: [String]
    }
    var tracks: [Item]
    var playlists: [List]
}
