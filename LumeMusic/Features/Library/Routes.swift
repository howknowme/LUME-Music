import LumeCore
import SwiftUI

enum TrackSource: Hashable {
    case all, favorites, recentlyAdded, history, mostPlayed
    case album(String), artist(String), genre(String), folder(String)
    case smart(SmartPlaylist), mood(Mood), forgotten

    @MainActor
    func tracks(in library: LibraryStore) -> [Track] {
        switch self {
        case .all: return library.tracks
        case .favorites: return library.favorites
        case .recentlyAdded: return library.recentlyAdded
        case .history: return library.recentlyPlayed
        case .mostPlayed: return library.mostPlayed
        case .album(let id): return library.tracks(library.albums.first { $0.id == id }?.trackIDs ?? [])
        case .artist(let name): return library.tracks.filter { $0.displayArtist == name }
        case .genre(let name): return library.tracks.filter { $0.genre == name }
        case .folder(let name): return library.tracks.filter { $0.folder == name }
        case .smart(let list): return library.smart(list)
        case .mood(let mood): return library.tracks(mood.tracks(library.facts))
        case .forgotten: return library.smart(.forgotten)
        }
    }

    var title: String {
        switch self {
        case .all: return L("Songs")
        case .favorites: return L("Favorites")
        case .recentlyAdded: return L("Recently Added")
        case .history: return L("History")
        case .mostPlayed: return L("Most Played")
        case .album(let id): return id.components(separatedBy: "\u{1}").first ?? ""
        case .artist(let name), .genre(let name), .folder(let name): return name
        case .smart(let list): return list.title
        case .mood(let mood): return mood.title
        case .forgotten: return L("Forgotten Gems")
        }
    }
}

extension SmartPlaylist {
    var title: String {
        switch self {
        case .topWeek: return L("Top of the Week")
        case .topMonth: return L("Top of the Month")
        case .topYear: return L("Top of the Year")
        case .recentlyAdded: return L("Recently Added")
        case .forgotten: return L("Not Played Lately")
        case .favoriteArtists: return L("Favorite Artists")
        case .oftenSkipped: return L("Often Skipped")
        }
    }
}

extension Mood {
    var title: String {
        switch self {
        case .energy: return L("Energy")
        case .chill: return L("Chill")
        case .focus: return L("Focus")
        case .night: return L("Night")
        }
    }
    var symbol: String {
        switch self {
        case .energy: return "bolt.fill"
        case .chill: return "leaf.fill"
        case .focus: return "scope"
        case .night: return "moon.stars.fill"
        }
    }
}

enum Route: Hashable {
    case tracks(TrackSource)
    case artists, albums, genres, folders, statistics
    case playlist(UUID)
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .tracks(let source): TrackListView(source: source)
        case .artists: GroupListView(kind: .artists)
        case .albums: AlbumGridView()
        case .genres: GroupListView(kind: .genres)
        case .folders: GroupListView(kind: .folders)
        case .statistics: StatisticsView()
        case .playlist(let id): PlaylistDetailView(playlistID: id)
        }
    }
}
