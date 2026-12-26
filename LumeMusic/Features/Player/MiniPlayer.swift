import SwiftUI

/// Lives in the tab bar's glass accessory. Swipe sideways to skip, up to expand.
struct MiniPlayer: View {
    @Environment(\.accent) private var accent
    @Environment(PlayerController.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(UIState.self) private var ui
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @State private var drag: CGFloat = 0

    var body: some View {
        if let track = player.current {
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    ArtworkView(artworkID: track.artworkID, seed: track.album + track.artist, size: 34, radius: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(track.displayArtist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .offset(x: drag)
                .contentShape(Rectangle())
                .onTapGesture { ui.playerPresented = true }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("miniPlayer")
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 34, height: 34)
                }
                .accessibilityLabel(player.isPlaying ? L("Pause") : L("Play"))
                .accessibilityIdentifier("miniPlayPause")
                if placement != .inline {
                    Button { player.next() } label: {
                        Image(systemName: "forward.fill").frame(width: 34, height: 34)
                    }
                    .accessibilityLabel(L("Next"))
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .overlay(alignment: .bottom) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(accent)
                        .frame(width: proxy.size.width * (player.duration > 0 ? player.position / player.duration : 0), height: 2)
                }
                .frame(height: 2)
                .padding(.horizontal, 18)
                .accessibilityHidden(true)
            }
            .gesture(DragGesture(minimumDistance: 15)
                .onChanged { drag = $0.translation.width * 0.4 }
                .onEnded { value in
                    let t = value.translation
                    if t.height < -30 && abs(t.height) > abs(t.width) {
                        ui.playerPresented = true
                    } else if t.width < -60 {
                        player.next()
                    } else if t.width > 60 {
                        player.previous()
                    }
                    withAnimation(.bouncy) { drag = 0 }
                })
        } else if library.tracks.isEmpty {
            // A status, not a button: importing is offered by the screen above.
            Text(L("Nothing Playing")).font(.subheadline).foregroundStyle(.secondary)
        } else {
            Button {
                player.play(library.tracks, shuffle: true)
            } label: {
                Label(L("Shuffle All"), systemImage: "shuffle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
