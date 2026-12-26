import SwiftUI

/// Actions available on any track.
struct TrackMenu: View {
    let track: Track
    @Environment(PlayerController.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(UIState.self) private var ui

    var body: some View {
        Button(L("Play Next"), systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(track) }
        Button(L("Add to Queue"), systemImage: "text.append") { player.addToQueue(track) }
        Button(track.isFavorite ? L("Remove from Favorites") : L("Add to Favorites"),
               systemImage: track.isFavorite ? "heart.slash" : "heart") { library.toggleFavorite(track) }
        Menu(L("Add to Playlist"), systemImage: "music.note.list") {
            Button(L("New Playlist"), systemImage: "plus") { ui.newPlaylistIDs = [track.id] }
            ForEach(library.playlists) { playlist in
                Button(playlist.name) { library.add([track.id], to: playlist) }
            }
        }
        Button(L("Edit Info"), systemImage: "pencil") { ui.editingTrack = track }
        Button(L("Audio Details"), systemImage: "info.circle") { ui.infoTrack = track }
        ShareLink(item: track.url) { Label(L("Share File"), systemImage: "square.and.arrow.up") }
        Button(L("Delete from Library"), systemImage: "trash", role: .destructive) { ui.deletingIDs = [track.id] }
    }
}

struct TrackRow: View {
    @Environment(\.accent) private var accent
    let track: Track
    var index: Int?
    @Environment(PlayerController.self) private var player

    var body: some View {
        let isCurrent = player.current?.id == track.id
        HStack(spacing: 12) {
            if let index {
                Text("\(index)").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.secondaryText).frame(width: 26)
            }
            ArtworkView(artworkID: track.artworkID, seed: track.album + track.artist, size: 48, radius: 9)
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.5))
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                            .foregroundStyle(.white)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(.body.weight(.medium)).lineLimit(1)
                    .foregroundStyle(isCurrent ? accent : Color.primary)
                Text(track.displayArtist).font(.subheadline).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 8)
            if track.isFavorite {
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(Theme.love).accessibilityLabel(L("Favorite"))
            }
            Text(TimeText.format(track.duration)).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondaryText)
        }
        .contentShape(Rectangle())
    }
}

private struct TrackSheets: ViewModifier {
    let insidePlayer: Bool
    @Environment(UIState.self) private var ui
    @Environment(LibraryStore.self) private var library
    @State private var playlistName = ""

    /// Only the front-most hierarchy presents.
    private var active: Bool { ui.playerPresented == insidePlayer }

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { active ? ui.editingTrack : nil }, set: { ui.editingTrack = $0 })) { MetadataEditor(track: $0) }
            .sheet(item: Binding(get: { active ? ui.infoTrack : nil }, set: { ui.infoTrack = $0 })) { TrackInfoView(track: $0) }
            .confirmationDialog(L("Delete from Library"),
                                isPresented: Binding(get: { active && !ui.deletingIDs.isEmpty }, set: { if !$0 { ui.deletingIDs = [] } }),
                                titleVisibility: .visible) {
                Button(Lf("Delete %d songs", ui.deletingIDs.count), role: .destructive) {
                    library.delete(ui.deletingIDs)
                    ui.deletingIDs = []
                }
            } message: {
                Text(L("The files will be removed from this iPhone."))
            }
            .alert(L("New Playlist"), isPresented: Binding(get: { active && ui.newPlaylistIDs != nil }, set: { if !$0 { ui.newPlaylistIDs = nil } })) {
                TextField(L("Name"), text: $playlistName)
                Button(L("Create")) {
                    let name = playlistName.trimmingCharacters(in: .whitespaces)
                    library.createPlaylist(name: name.isEmpty ? L("New Playlist") : name, trackIDs: ui.newPlaylistIDs ?? [])
                    ui.newPlaylistIDs = nil
                    playlistName = ""
                }
                Button(L("Cancel"), role: .cancel) { ui.newPlaylistIDs = nil }
            }
    }
}

extension View {
    func trackSheets(insidePlayer: Bool) -> some View { modifier(TrackSheets(insidePlayer: insidePlayer)) }
}
