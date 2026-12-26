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
            LazyVStack(alignment: .leading, spacing: 28) {
                HomeHeader(showSettings: $showSettings)
                if library.tracks.isEmpty {
                    OnboardingView(importFiles: { ui.importerPresented = true }, transfer: { showTransfer = true })
                } else {
                    GlassChips(values: Filter.allCases, selection: $filter, title: \.title)
                    content
                }
            }
            .padding(.bottom, 24)
        }
        .screenBackground()
        // There is no navigation bar, so content would otherwise scroll under the clock.
        .safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(.ultraThinMaterial)
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showTransfer) { TransferView() }
    }

    @ViewBuilder private var content: some View {
        let recent = Array(library.recentlyPlayed.prefix(12))
        let favorites = Array(library.favorites.prefix(12))
        if filter == .all || filter == .recent {
            if let track = player.current { continueCard(track) }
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

    private func continueCard(_ track: Track) -> some View {
        Button { player.isPlaying ? (ui.playerPresented = true) : player.resume() } label: {
            HStack(spacing: 14) {
                ArtworkView(artworkID: track.artworkID, seed: track.album + track.artist, size: 76, radius: 14)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Continue Listening")).font(.caption.weight(.semibold)).foregroundStyle(accent)
                    Text(track.title).font(.headline).lineLimit(1)
                    Text(track.displayArtist).font(.subheadline).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    ProgressView(value: min(player.position, player.duration), total: max(player.duration, 1))
                }
                Image(systemName: player.isPlaying ? "waveform" : "play.fill")
                    .font(.title2)
                    .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                    .frame(width: 44, height: 44)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .padding(.horizontal, 20)
    }

    @ViewBuilder private func shelf(_ title: String, _ tracks: [Track], _ source: TrackSource) -> some View {
        if !tracks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: title, destination: Route.tracks(source))
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            Button { player.play(tracks, startAt: index) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkView(artworkID: track.artworkID, seed: track.album + track.artist, size: 142, radius: 16)
                                    Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(track.displayArtist).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                }
                                .frame(width: 142)
                            }
                            .buttonStyle(.plain)
                            .contextMenu { TrackMenu(track: track) }
                            .scrollTransition { view, phase in view.scaleEffect(phase.isIdentity ? 1 : 0.94) }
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
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader<Route>(title: L("Made for You"))
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    mixCard(L("Daily Mix"), "sparkles", [Color(hex: "7C3AED"), Color(hex: "2E1065")]) {
                        let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
                        player.play(library.tracks(Recommendations.dailyMix(library.facts, day: day)))
                    }
                    mixCard(L("Random Mix"), "shuffle", [Color(hex: "DB2777"), Color(hex: "500724")]) {
                        player.play(library.tracks, shuffle: true)
                    }
                    ForEach(Mood.allCases) { mood in
                        let ids = mood.tracks(library.facts)
                        if !ids.isEmpty {
                            mixCard(mood.title, mood.symbol, [Color(hex: "9333EA"), Color(hex: "831843")]) {
                                player.play(library.tracks(ids), shuffle: true)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func mixCard(_ title: String, _ symbol: String, _ colors: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading) {
                Image(systemName: symbol).font(.title)
                Spacer()
                Text(title).font(.headline)
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(width: 156, height: 124, alignment: .leading)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
                                    ArtworkView(artworkID: library.track(group.trackIDs.first)?.artworkID, seed: group.name, size: 96, radius: 48)
                                    Text(group.name).font(.caption.weight(.medium)).lineLimit(1).frame(width: 96)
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

private struct HomeHeader: View {
    @Environment(\.accent) private var accent
    @Binding var showSettings: Bool
    @State private var photo: PhotosPickerItem?
    @State private var avatar: UIImage?

    private var avatarURL: URL { Storage.root.appendingPathComponent("avatar.jpg") }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: return L("Good morning")
        case 12..<18: return L("Good afternoon")
        case 18..<23: return L("Good evening")
        default: return L("Good night")
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $photo, matching: .images) {
                Group {
                    if let avatar {
                        Image(uiImage: avatar).resizable().scaledToFill()
                    } else {
                        Image(systemName: "person.fill").font(.title3).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(LinearGradient(colors: [accent, Theme.secondaryAccent], startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(Circle())
            }
            .accessibilityLabel(L("Profile Picture"))
            VStack(alignment: .leading, spacing: 0) {
                Text("LUME").font(.caption2.weight(.heavy)).tracking(3).foregroundStyle(Theme.gradient(accent))
                Text(greeting).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer()
            GlassIconButton(symbol: "gearshape.fill", label: L("Settings")) { showSettings = true }
                .accessibilityIdentifier("settings")
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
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
