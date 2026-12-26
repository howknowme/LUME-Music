import PhotosUI
import SwiftUI

struct MetadataEditor: View {
    let track: Track
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var genre = ""
    @State private var year = ""
    @State private var number = ""
    @State private var artworkID: String?
    @State private var photo: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        PhotosPicker(selection: $photo, matching: .images) {
                            ArtworkView(artworkID: artworkID, seed: album + artist, size: 160, radius: 16)
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: "photo.badge.plus").padding(8).glassEffect(.regular, in: .circle).padding(6)
                                }
                        }
                        .accessibilityLabel(L("Choose Cover"))
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField(L("Title"), text: $title)
                    TextField(L("Artist"), text: $artist)
                    TextField(L("Album"), text: $album)
                    TextField(L("Genre"), text: $genre)
                    TextField(L("Year"), text: $year).keyboardType(.numberPad)
                    TextField(L("Track Number"), text: $number).keyboardType(.numberPad)
                } footer: {
                    Text(L("Changes are saved in your library. The audio file is not modified."))
                }
            }
            .navigationTitle(L("Edit Info"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        track.title = title.isEmpty ? track.title : title
                        track.artist = artist
                        track.album = album
                        track.genre = genre
                        track.year = Int(year) ?? 0
                        track.trackNumber = Int(number) ?? 0
                        track.artworkID = artworkID
                        library.commit()
                        dismiss()
                    }
                }
            }
            .onAppear {
                title = track.title
                artist = track.artist
                album = track.album
                genre = track.genre
                year = track.year > 0 ? String(track.year) : ""
                number = track.trackNumber > 0 ? String(track.trackNumber) : ""
                artworkID = track.artworkID
            }
            .onChange(of: photo) {
                Task {
                    if let data = try? await photo?.loadTransferable(type: Data.self) { artworkID = ArtworkStore.save(data) }
                }
            }
        }
    }
}

struct TrackInfoView: View {
    let track: Track
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                row("Format", track.qualityDescription)
                row("Duration", TimeText.format(track.duration))
                row("Channels", track.channels > 0 ? "\(track.channels)" : "—")
                row("File Size", Storage.format(Int64(track.fileSize)))
                row("File Name", track.originalName)
                row("Plays", "\(track.playCount)")
                row("Added", track.dateAdded.formatted(date: .abbreviated, time: .shortened))
                if let gain = track.replayGainDB { row("Loudness Gain", String(format: "%+.1f dB", gain)) }
            }
            .navigationTitle(L("Audio Details"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(L(title), value: value)
    }
}
