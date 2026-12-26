import LumeCore
import PhotosUI
import SwiftUI

struct HomeView: View {
    @Environment(\.accent) private var accent
    private enum Filter: CaseIterable {
        case all, recent, favorites, mixes
        var title: String {
            switch self {
            case .all: return L("All")
            case .recent: return L("Recent")
            case .favorites: return L("Favorites")
            case .mixes: return L("Mixes")
            }
        }
    }

    @Environment(LibraryStore.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(UIState.self) private var ui
    @State private var filter = Filter.all
    @State private var showSettings = false
    @State private var showTransfer = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                if library.tracks.isEmpty {
                    OnboardingView(importFiles: { ui.importerPresented = true }, transfer: { showTransfer = true })
                } else {
                    GlassChips(values: Filter.allCases, selection: $filter, title: \.title)
                    content
                }
            }
            .padding(.bottom, 24)
        }
        // The onboarding brings its own headline.
        .navigationTitle(library.tracks.isEmpty ? "" : greeting)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Settings"), systemImage: "gearshape") { showSettings = true }
                    .accessibilityIdentifier("settings")
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { AvatarPicker() }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showTransfer) { TransferView() }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: return L("Good morning")
        case 12..<18: return L("Good afternoon")
        case 18..<23: return L("Good evening")
        default: return L("Good night")
        }
    }

    @ViewBuilder private var content: some View {
        let recent = Array(library.recentlyPlayed.prefix(12))
        let favorites = Array(library.favorites.prefix(12))
        if filter == .all || filter == .recent {
            if let track = player.current ?? recent.first { resumeHero(track, recent: recent) }
            shelf(L("Recently Played"), recent, .history)
        }
        if filter == .all || filter == .favorites {
            shelf(L("Favorites"), favorites, .favorites)
        }
        if filter == .favorites && favorites.isEmpty {
            ContentUnavailableView(L("No Favorites Yet"), systemImage: "heart", description: Text(L("Double-tap a cover to add it.")))
        }
        if filter == .all || filter == .mixes { mixes }
        if filter == .all || filter == .recent {
            shelf(L("Recently Added"), Array(library.recentlyAdded.prefix(12)), .recentlyAdded)
        }
        if filter == .all {
            artists
            albums
            shelf(L("Most Played"), Array(library.mostPlayed.prefix(12)), .mostPlayed)
            shelf(L("Forgotten Gems"), Array(library.smart(.forgotten).prefix(12)), .forgotten)
        }
    }

    /// Where you left off, drawn as the track itself.
    private func resumeHero(_ track: Track, recent: [Track]) -> some View {
        let isCurrent = player.current?.id == track.id
        return Button {
            if !isCurrent { player.play(recent) }
            else if player.isPlaying { ui.playerPresented = true }
            else { player.resume() }
        } label: {
            HStack(spacing: 16) {
                ArtworkView(artworkID: track.artworkID, seed: track.album + track.artist, size: 128)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Continue Listening")).font(.footnote).foregroundStyle(Theme.secondaryText)
                    Text(track.title).font(.display(.headline)).lineLimit(2)
                    Text(track.displayArtist).font(.subheadline).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    Spacer(minLength: 4)
                    TrackWaveform(track: track, progress: isCurrent ? player.position / max(player.duration, 1) : 0,
                                  played: accent, rest: Color.primary.opacity(0.2))
                        .frame(height: 30)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 128)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
    }

    @ViewBuilder private func shelf(_ title: String, _ tracks: [Track], _ source: TrackSource) -> some View {
        if !tracks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: title, destination: Route.tracks(source))
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            Button { player.play(tracks, startAt: index) } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    ArtworkView(artworkID: track.artworkID, seed: track.album + track.artist, size: 150)
                                    Text(track.title).font(.subheadline).lineLimit(1)
                                    Text(track.displayArtist).font(.subheadline).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                }
                                .frame(width: 150)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { TrackMenu(track: track) }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }

    private var mixes: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader<Route>(title: L("Made for You"))
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
                    let daily = library.tracks(Recommendations.dailyMix(library.facts, day: day))
                    mix(L("Daily Mix"), daily) { player.play(daily) }
                    mix(L("Random Mix"), library.tracks.reversed()) { player.play(library.tracks, shuffle: true) }
                    ForEach(Mood.allCases) { mood in
                        let tracks = library.tracks(mood.tracks(library.facts))
                        if !tracks.isEmpty {
                            mix(mood.title, tracks) { player.play(tracks, shuffle: true) }
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func mix(_ title: String, _ tracks: [Track], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                MixCover(tracks: tracks).frame(width: 150, height: 150)
                Text(title).font(.subheadline).lineLimit(1)
                Text(Lf("%d songs", tracks.count)).font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
            .frame(width: 150, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var artists: some View {
        let favorite = Set(library.smart(.favoriteArtists).map(\.displayArtist))
        let groups = library.artists.filter { favorite.isEmpty || favorite.contains($0.name) }.prefix(12)
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: favorite.isEmpty ? L("Artists") : L("Favorite Artists"), destination: Route.artists)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 16) {
                        ForEach(Array(groups)) { group in
                            NavigationLink(value: Route.tracks(.artist(group.name))) {
                                VStack(spacing: 8) {
                                    ArtworkView(artworkID: library.track(group.trackIDs.first)?.artworkID, seed: group.name, size: 104, radius: 52)
                                    Text(group.name).font(.caption.weight(.medium)).lineLimit(1).frame(width: 104)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    @ViewBuilder private var albums: some View {
        let albums = library.albums.prefix(12)
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: L("Albums"), destination: Route.albums)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(albums)) { album in
                            NavigationLink(value: Route.tracks(.album(album.id))) { AlbumCard(group: album).frame(width: 156) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

/// A mix looks like what is in it: four of its covers.
private struct MixCover: View {
    let tracks: [Track]

    /// The first track of up to four different covers.
    private var covers: [Track] {
        var seen = Set<String>()
        var covers: [Track] = []
        for track in tracks where covers.count < 4 {
            if seen.insert(track.artworkID ?? track.album + track.artist).inserted { covers.append(track) }
        }
        return covers
    }

    var body: some View {
        let shown = covers
        Group {
            if shown.count == 4 {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow { tile(shown[0]); tile(shown[1]) }
                    GridRow { tile(shown[2]); tile(shown[3]) }
                }
            } else if let first = shown.first {
                tile(first)
            } else {
                PlaceholderArtwork(seed: "")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.artworkRadius, style: .continuous))
    }

    private func tile(_ track: Track) -> some View {
        ArtworkView(artworkID: track.artworkID, seed: track.album + track.artist, radius: 0)
    }
}

private struct AvatarPicker: View {
    @State private var photo: PhotosPickerItem?
    @State private var avatar: UIImage?

    private var avatarURL: URL { Storage.root.appendingPathComponent("avatar.jpg") }

    var body: some View {
        PhotosPicker(selection: $photo, matching: .images) {
            if let avatar {
                Image(uiImage: avatar).resizable().scaledToFill().frame(width: 30, height: 30).clipShape(Circle())
            } else {
                Image(systemName: "person.crop.circle")
            }
        }
        .accessibilityLabel(L("Profile Picture"))
        .onAppear { avatar = UIImage(contentsOfFile: avatarURL.path) }
        .onChange(of: photo) {
            Task {
                guard let data = try? await photo?.loadTransferable(type: Data.self), let image = UIImage(data: data),
                      let small = await image.byPreparingThumbnail(ofSize: CGSize(width: 200, height: 200 * image.size.height / max(image.size.width, 1))) else { return }
                try? small.jpegData(compressionQuality: 0.9)?.write(to: avatarURL, options: .atomic)
                avatar = small
            }
        }
    }
}
