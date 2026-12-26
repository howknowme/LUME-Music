import LumeCore
import SwiftUI

struct LibraryView: View {
    @Environment(\.accent) private var accent
    @Environment(LibraryStore.self) private var library
    @Environment(UIState.self) private var ui
    @Environment(Importer.self) private var importer
    @State private var showTransfer = false
    @State private var showLink = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                row(.tracks(.all), "songs", L("Songs"), "music.note", library.tracks.count)
                row(.artists, "artists", L("Artists"), "music.mic", library.artists.count)
                row(.albums, "albums", L("Albums"), "square.stack", library.albums.count)
                row(.genres, "genres", L("Genres"), "guitars", library.genres.count)
                row(.folders, "folders", L("Folders"), "folder", library.folders.count)
                row(.tracks(.favorites), "favorites", L("Favorites"), "heart", library.favorites.count)
                row(.tracks(.recentlyAdded), "added", L("Recently Added"), "clock.badge", library.tracks.count)
                row(.tracks(.history), "history", L("History"), "clock.arrow.circlepath", library.recentlyPlayed.count)
                row(.statistics, "recap", "LUME Recap", "chart.bar.xaxis", nil)
                recentAlbums
            }
            .padding(.bottom, 24)
        }
        .navigationTitle(L("Library"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu(L("Add Music"), systemImage: "plus") {
                    Button(L("Import from Files"), systemImage: "folder") { ui.importerPresented = true }
                    Button(L("Wi-Fi Transfer"), systemImage: "wifi") { showTransfer = true }
                    Button(L("Download from Link"), systemImage: "link") { showLink = true }
                }
            }
        }
        .sheet(isPresented: $showTransfer) { TransferView() }
        .sheet(isPresented: $showLink) { LinkImportView() }
    }

    private func row(_ route: Route, _ id: String, _ title: String, _ symbol: String, _ count: Int?) -> some View {
        NavigationLink(value: route) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: symbol).font(.title3).foregroundStyle(accent).frame(width: 32)
                    Text(title).font(.title3)
                    Spacer()
                    if let count { Text("\(count)").foregroundStyle(Theme.secondaryText).monospacedDigit() }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 12)
                Divider().padding(.leading, 46)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .accessibilityIdentifier("library." + id)
    }

    private func added(_ album: NamedGroup) -> Date {
        album.trackIDs.compactMap { library.track($0)?.dateAdded }.max() ?? .distantPast
    }

    @ViewBuilder private var recentAlbums: some View {
        let dated: [(album: NamedGroup, date: Date)] = library.albums.map { ($0, added($0)) }
        let albums: [NamedGroup] = dated.sorted { $0.date > $1.date }.prefix(8).map { $0.album }
        if !albums.isEmpty {
            SectionHeader<Route>(title: L("Recently Added")).padding(.top, 30).padding(.bottom, 12)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                ForEach(albums) { album in
                    NavigationLink(value: Route.tracks(.album(album.id))) { AlbumCard(group: album) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
    }
}

struct TrackListView: View {
    let source: TrackSource
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(UIState.self) private var ui
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<UUID>()
    @State private var sort = SortOrder.standard

    private enum SortOrder: CaseIterable {
        case standard, title, artist, duration
        var label: String {
            switch self {
            case .standard: return L("Default")
            case .title: return L("Title")
            case .artist: return L("Artist")
            case .duration: return L("Duration")
            }
        }
    }

    private var tracks: [Track] {
        let list = source.tracks(in: library)
        switch sort {
        case .standard: return list
        case .title: return list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: return list.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .duration: return list.sorted { $0.duration < $1.duration }
        }
    }

    var body: some View {
        let tracks = tracks
        List(selection: $selection) {
            if !tracks.isEmpty {
                Section {
                    PlayShuffleButtons(play: { player.play(tracks) }, shuffle: { player.play(tracks, shuffle: true) })
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                }
            }
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                Button { player.play(tracks, startAt: index) } label: { TrackRow(track: track) }
                    .buttonStyle(.plain)
                    .contextMenu { TrackMenu(track: track) }
                    .swipeActions(edge: .leading) {
                        Button(L("Play Next"), systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(track) }
                            .tint(.indigo)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(L("Delete"), systemImage: "trash", role: .destructive) { ui.deletingIDs = [track.id] }
                        Button(L("Favorite"), systemImage: "heart") { library.toggleFavorite(track) }.tint(.pink)
                    }
                    .listRowBackground(Color.clear)
                    .tag(track.id)
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .navigationTitle(source.title)
        .overlay {
            if tracks.isEmpty { ContentUnavailableView(L("Nothing Here Yet"), systemImage: "music.note") }
        }
        .toolbar {
            if editMode.isEditing && !selection.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu(L("Actions"), systemImage: "ellipsis.circle") {
                        Menu(L("Add to Playlist"), systemImage: "music.note.list") {
                            Button(L("New Playlist"), systemImage: "plus") { ui.newPlaylistIDs = Array(selection) }
                            ForEach(library.playlists) { p in Button(p.name) { library.add(Array(selection), to: p) } }
                        }
                        Button(L("Add to Favorites"), systemImage: "heart") {
                            for t in library.tracks(Array(selection)) { t.isFavorite = true }
                            library.commit()
                        }
                        Button(L("Delete from Library"), systemImage: "trash", role: .destructive) { ui.deletingIDs = Array(selection) }
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if editMode.isEditing {
                    Button(L("Done")) {
                        withAnimation { editMode = .inactive }
                        selection = []
                    }
                } else {
                    Menu(L("Options"), systemImage: "line.3.horizontal.decrease") {
                        Picker(L("Sort By"), selection: $sort) {
                            ForEach(SortOrder.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Button(L("Select"), systemImage: "checkmark.circle") { withAnimation { editMode = .active } }
                    }
                }
            }
        }
    }
}

struct GroupListView: View {
    @Environment(\.accent) private var accent
    enum Kind { case artists, genres, folders }
    let kind: Kind
    @Environment(LibraryStore.self) private var library

    var body: some View {
        let groups = kind == .artists ? library.artists : (kind == .genres ? library.genres : library.folders)
        List(groups) { group in
            NavigationLink(value: Route.tracks(source(group.name))) {
                HStack(spacing: 14) {
                    if kind == .artists {
                        let first = library.track(group.trackIDs.first)
                        ArtworkView(artworkID: first?.artworkID, seed: group.name, size: 52, radius: 26)
                    } else {
                        Image(systemName: kind == .genres ? "guitars" : "folder.fill")
                            .font(.title3).foregroundStyle(accent).frame(width: 36)
                    }
                    VStack(alignment: .leading) {
                        Text(group.name).font(.body.weight(.medium)).lineLimit(1)
                        Text(songCount(group.trackIDs.count)).font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .navigationTitle(kind == .artists ? L("Artists") : (kind == .genres ? L("Genres") : L("Folders")))
        .overlay {
            if groups.isEmpty { ContentUnavailableView(L("Nothing Here Yet"), systemImage: "music.note") }
        }
    }

    private func source(_ name: String) -> TrackSource {
        switch kind {
        case .artists: return .artist(name)
        case .genres: return .genre(name)
        case .folders: return .folder(name)
        }
    }
}

struct AlbumCard: View {
    let group: NamedGroup
    @Environment(LibraryStore.self) private var library

    var body: some View {
        let first = library.track(group.trackIDs.first)
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(artworkID: first?.artworkID, seed: group.name + group.detail, radius: Theme.artworkRadius)
            Text(group.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(group.detail).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct AlbumGridView: View {
    @Environment(LibraryStore.self) private var library

    var body: some View {
        let albums = library.albums
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                ForEach(albums) { album in
                    NavigationLink(value: Route.tracks(.album(album.id))) { AlbumCard(group: album) }.buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .navigationTitle(L("Albums"))
        .overlay {
            if albums.isEmpty { ContentUnavailableView(L("Nothing Here Yet"), systemImage: "square.stack") }
        }
    }
}
