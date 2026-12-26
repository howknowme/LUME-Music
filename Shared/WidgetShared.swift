import AppIntents
import Foundation
#if !WIDGET
import UIKit
#endif

/// Compiled into both the app and the widget extension.
struct WidgetSnapshot: Codable {
    struct Item: Codable, Hashable {
        var id: UUID
        var title: String
        var artist: String
        var artwork: String?
    }
    struct List: Codable, Hashable {
        var id: UUID
        var name: String
    }
    var current: Item?
    var isPlaying = false
    var recent: [Item] = []
    var favoriteCount = 0
    var playlists: [List] = []
}

enum WidgetStore {
    static let appGroup = "group.com.howknowme.lume"

    /// Nil when the app was signed without the App Group capability.
    static var directory: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) }

    static func load() -> WidgetSnapshot {
        guard let url = directory?.appendingPathComponent("snapshot.json"), let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return WidgetSnapshot() }
        return snapshot
    }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let url = directory?.appendingPathComponent("snapshot.json"), let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func artworkURL(_ name: String) -> URL? { directory?.appendingPathComponent(name) }

    #if !WIDGET
    static func copyArtwork(_ id: String?) -> String? {
        guard let id, let target = artworkURL("art-\(id).jpg") else { return nil }
        if !FileManager.default.fileExists(atPath: target.path) {
            guard let data = ArtworkStore.image(id, pixels: 400)?.jpegData(compressionQuality: 0.8),
                  (try? data.write(to: target, options: .atomic)) != nil else { return nil }
        }
        return target.lastPathComponent
    }
    #endif
}

enum PlayerCommand: Sendable {
    case toggle, next, previous, playFavorites, shuffleAll
    case playPlaylist(UUID)
}

/// The app installs the handler; audio intents always run in the app process.
enum IntentBridge {
    @MainActor static var handler: (@MainActor (PlayerCommand) async -> Void)?
}

struct TogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    func perform() async throws -> some IntentResult {
        await IntentBridge.handler?(.toggle)
        return .result()
    }
}

struct NextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Track"
    func perform() async throws -> some IntentResult {
        await IntentBridge.handler?(.next)
        return .result()
    }
}

struct PreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous Track"
    func perform() async throws -> some IntentResult {
        await IntentBridge.handler?(.previous)
        return .result()
    }
}

struct PlayFavoritesIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Favorites"
    func perform() async throws -> some IntentResult {
        await IntentBridge.handler?(.playFavorites)
        return .result()
    }
}

struct ShuffleLibraryIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Shuffle My Music"
    func perform() async throws -> some IntentResult {
        await IntentBridge.handler?(.shuffleAll)
        return .result()
    }
}

struct PlaylistEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static let defaultQuery = PlaylistQuery()
    var id: UUID
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct PlaylistQuery: EntityQuery {
    private var all: [PlaylistEntity] { WidgetStore.load().playlists.map { PlaylistEntity(id: $0.id, name: $0.name) } }
    func entities(for identifiers: [UUID]) async throws -> [PlaylistEntity] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [PlaylistEntity] { all }
}

struct PlayPlaylistIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Playlist"
    @Parameter(title: "Playlist") var playlist: PlaylistEntity

    init() {}
    init(playlist: PlaylistEntity) { self.playlist = playlist }

    func perform() async throws -> some IntentResult {
        await IntentBridge.handler?(.playPlaylist(playlist.id))
        return .result()
    }
}
