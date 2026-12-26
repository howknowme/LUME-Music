import LumeCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct PlaylistCover: View {
    let playlist: Playlist
    var size: CGFloat? = nil
    var radius: CGFloat = 10
    @Environment(LibraryStore.self) private var library

    var body: some View {
        ArtworkView(artworkID: playlist.artworkID ?? library.tracks(playlist.trackIDs).lazy.compactMap(\.artworkID).first,
                    seed: playlist.name, size: size, radius: radius)
    }
}

struct PlaylistsView: View {
    @Environment(\.accent) private var accent
    @Environment(LibraryStore.self) private var library
    @Environment(UIState.self) private var ui
    @State private var importingM3U = false

    var body: some View {
        let pinned = library.playlists.filter(\.isPinned)
        let unpinned = library.playlists.filter { !$0.isPinned }
        let folders = Set(unpinned.map(\.folder)).sorted()
        List {
            if !pinned.isEmpty {
                Section(L("Pinned")) { ForEach(pinned) { row($0) } }
            }
            ForEach(folders, id: \.self) { folder in
                Section(folder.isEmpty ? L("My Playlists") : folder) {
                    ForEach(unpinned.filter { $0.folder == folder }) { row($0) }
                }
            }
            if library.playlists.isEmpty {
                Button(L("New Playlist"), systemImage: "plus") { ui.newPlaylistIDs = [] }
                    .listRowBackground(Color.clear)
            }
            Section(L("Smart Playlists")) {
                ForEach(SmartPlaylist.allCases) { smart in
                    NavigationLink(value: Route.tracks(.smart(smart))) { Label(smart.title, systemImage: "sparkles") }
                        .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .screenBackground()
        .navigationTitle(L("Playlists"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu(L("Add"), systemImage: "plus") {
                    Button(L("New Playlist"), systemImage: "music.note.list") { ui.newPlaylistIDs = [] }
                    Button(L("Import M3U"), systemImage: "square.and.arrow.down") { importingM3U = true }
                }
            }
        }
        .fileImporter(isPresented: $importingM3U,
                      allowedContentTypes: [.m3uPlaylist, .plainText] + [UTType(filenameExtension: "m3u8")].compactMap { $0 }) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                library.importM3U(text: text, name: url.deletingPathExtension().lastPathComponent)
            }
        }
    }

    private func row(_ playlist: Playlist) -> some View {
        NavigationLink(value: Route.playlist(playlist.id)) {
            HStack(spacing: 12) {
                PlaylistCover(playlist: playlist, size: 56)
                VStack(alignment: .leading) {
                    Text(playlist.name).font(.body.weight(.medium)).lineLimit(1)
                    Text(Lf("%d songs", playlist.trackIDs.count)).font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if playlist.isPinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(accent) }
            }
        }
        .listRowBackground(Color.clear)
        .contextMenu {
            Button(playlist.isPinned ? L("Unpin") : L("Pin"), systemImage: "pin") {
                playlist.isPinned.toggle()
                library.commit()
            }
            Button(L("Duplicate"), systemImage: "plus.square.on.square") { library.duplicate(playlist) }
            Button(L("Delete"), systemImage: "trash", role: .destructive) { library.delete(playlist) }
        }
    }
}

struct PlaylistDetailView: View {
    let playlistID: UUID
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var adding = false
    @State private var confirmDelete = false
    @State private var exported: URL?

    var body: some View {
        let _ = library.revision
        if let playlist = library.playlists.first(where: { $0.id == playlistID }) {
            content(playlist)
        } else {
            ContentUnavailableView(L("Nothing Here Yet"), systemImage: "music.note.list")
        }
    }

    private func content(_ playlist: Playlist) -> some View {
        let tracks = library.tracks(playlist.trackIDs)
        return List {
            VStack(spacing: 14) {
                PlaylistCover(playlist: playlist, size: 220, radius: 24)
                    .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
                Text(playlist.name).font(.title2.bold()).multilineTextAlignment(.center)
                if !playlist.details.isEmpty {
                    Text(playlist.details).font(.subheadline).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                }
                Text("\(Lf("%d songs", tracks.count)) · \(TimeText.format(tracks.reduce(0) { $0 + $1.duration }))")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
                PlayShuffleButtons(play: { player.play(tracks) }, shuffle: { player.play(tracks, shuffle: true) })
                    .disabled(tracks.isEmpty)
                Button(L("Add Songs"), systemImage: "plus") { adding = true }
                    .buttonStyle(.borderless)
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                Button { player.play(tracks, startAt: index) } label: { TrackRow(track: track) }
                    .buttonStyle(.plain)
                    .contextMenu { TrackMenu(track: track) }
                    .listRowBackground(Color.clear)
            }
            // Long-press and drag reorders; swipe removes from the playlist only.
            .onMove { source, destination in
                var ids = tracks.map(\.id)
                ids.move(fromOffsets: source, toOffset: destination)
                playlist.trackIDs = ids
                library.commit()
            }
            .onDelete { offsets in
                var ids = tracks.map(\.id)
                ids.remove(atOffsets: offsets)
                playlist.trackIDs = ids
                library.commit()
            }
        }
        .listStyle(.plain)
        .screenBackground()
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { EditButton() }
            ToolbarItem(placement: .primaryAction) {
                Menu(L("Options"), systemImage: "ellipsis") {
                    Button(L("Edit Playlist"), systemImage: "pencil") { editing = true }
                    Button(playlist.isPinned ? L("Unpin") : L("Pin"), systemImage: "pin") {
                        playlist.isPinned.toggle()
                        library.commit()
                    }
                    Button(L("Duplicate"), systemImage: "plus.square.on.square") { library.duplicate(playlist) }
                    Button(L("Export M3U8"), systemImage: "square.and.arrow.up") { exported = library.exportM3U(playlist) }
                    Button(L("Delete"), systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .sheet(isPresented: $editing) { PlaylistEditor(playlist: playlist) }
        .sheet(isPresented: $adding) { SongPicker(playlist: playlist) }
        .sheet(item: $exported) { ShareSheet(url: $0) }
        .confirmationDialog(L("Delete Playlist?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("Delete"), role: .destructive) {
                dismiss()
                library.delete(playlist)
            }
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct PlaylistEditor: View {
    let playlist: Playlist
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var details = ""
    @State private var folder = ""
    @State private var artworkID: String?
    @State private var photo: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(selection: $photo, matching: .images) { Label(L("Choose Cover"), systemImage: "photo") }
                    if artworkID != nil { Button(L("Remove Cover"), role: .destructive) { artworkID = nil } }
                }
                Section {
                    TextField(L("Name"), text: $name)
                    TextField(L("Description"), text: $details, axis: .vertical)
                    TextField(L("Playlist Folder"), text: $folder)
                }
            }
            .navigationTitle(L("Edit Playlist"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        if !name.trimmingCharacters(in: .whitespaces).isEmpty { playlist.name = name }
                        playlist.details = details
                        playlist.folder = folder.trimmingCharacters(in: .whitespaces)
                        playlist.artworkID = artworkID
                        library.commit()
                        dismiss()
                    }
                }
            }
            .onAppear {
                name = playlist.name
                details = playlist.details
                folder = playlist.folder
                artworkID = playlist.artworkID
            }
            .onChange(of: photo) {
                Task {
                    if let data = try? await photo?.loadTransferable(type: Data.self) { artworkID = ArtworkStore.save(data) }
                }
            }
        }
    }
}

private struct SongPicker: View {
    let playlist: Playlist
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var selection = Set<UUID>()
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List(query.isEmpty ? library.tracks : library.search(query), selection: $selection) { track in
                TrackRow(track: track).tag(track.id)
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(.active))
            .searchable(text: $query)
            .navigationTitle(L("Add Songs"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Add")) {
                        library.add(library.tracks.map(\.id).filter(selection.contains), to: playlist)
                        dismiss()
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
    }
}
