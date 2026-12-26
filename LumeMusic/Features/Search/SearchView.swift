import LumeCore
import SwiftUI

struct SearchView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(AppSettings.self) private var settings
    @State private var query = ""

    var body: some View {
        let results = query.isEmpty ? [] : library.search(query)
        let playlists = matchingPlaylists()
        List {
            if query.isEmpty {
                if !settings.searchHistory.isEmpty {
                    Section {
                        ForEach(settings.searchHistory, id: \.self) { item in
                            Button { query = item } label: { Label(item, systemImage: "clock.arrow.circlepath") }
                                .buttonStyle(.plain)
                                .listRowBackground(Color.clear)
                        }
                        .onDelete { settings.searchHistory.remove(atOffsets: $0) }
                    } header: {
                        HStack {
                            Text(L("Recent Searches"))
                            Spacer()
                            Button(L("Clear")) { settings.searchHistory = [] }.font(.caption)
                        }
                    }
                }
                Section(L("Browse Genres")) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                        ForEach(library.genres) { genre in
                            NavigationLink(value: Route.tracks(.genre(genre.name))) {
                                let first = library.track(genre.trackIDs.first)
                                ZStack(alignment: .bottomLeading) {
                                    ArtworkView(artworkID: first?.artworkID, seed: genre.name, radius: 16)
                                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                                            .clipShape(RoundedRectangle(cornerRadius: 16)))
                                    Text(genre.name).font(.headline).foregroundStyle(.white).padding(12).lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            } else {
                if !playlists.isEmpty {
                    Section(L("Playlists")) {
                        ForEach(playlists) { playlist in
                            NavigationLink(value: Route.playlist(playlist.id)) { Label(playlist.name, systemImage: "music.note.list") }
                                .listRowBackground(Color.clear)
                        }
                    }
                }
                if !results.isEmpty {
                    Section(L("Songs")) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, track in
                            Button {
                                settings.remember(search: query)
                                player.play(results, startAt: index)
                            } label: { TrackRow(track: track) }
                            .buttonStyle(.plain)
                            .contextMenu { TrackMenu(track: track) }
                            .listRowBackground(Color.clear)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .screenBackground()
        .navigationTitle(L("Search"))
        .searchable(text: $query, prompt: L("Songs, artists, albums, files"))
        .autocorrectionDisabled()
        .onSubmit(of: .search) { settings.remember(search: query) }
        .overlay {
            if !query.isEmpty && results.isEmpty && playlists.isEmpty { ContentUnavailableView.search(text: query) }
        }
    }

    private func matchingPlaylists() -> [Playlist] {
        guard !query.isEmpty else { return [] }
        let index = SearchIndex(library.playlists.map { .init(id: $0.id, fields: [$0.name, $0.details]) })
        return index.search(query).compactMap { id in library.playlists.first { $0.id == id } }
    }
}
