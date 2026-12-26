import LumeCore
import SwiftUI

struct NowPlayingView: View {
    @Environment(\.accent) private var accent
    private enum Panel: Identifiable {
        case queue, lyrics, equalizer
        var id: Self { self }
    }

    @Environment(PlayerController.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var panel: Panel?
    @State private var dragX: CGFloat = 0
    @State private var heart = 0

    var body: some View {
        ZStack {
            if let track = player.current {
                background(track)
                content(track)
            } else {
                Color.black.ignoresSafeArea()
                VStack(spacing: 16) {
                    ContentUnavailableView(L("Nothing Playing"), systemImage: "music.note")
                    Button(L("Close")) { dismiss() }.buttonStyle(.glass)
                }
            }
        }
        .foregroundStyle(.white)
        .sheet(item: $panel) { panel in
            Group {
                switch panel {
                case .queue: QueueView()
                case .lyrics: LyricsView()
                case .equalizer: EqualizerView()
                }
            }
            .presentationDetents(panel == .queue ? [.medium, .large] : [.large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: player.current?.id) {
            if player.current == nil { dismiss() }
        }
    }

    @ViewBuilder private func background(_ track: Track) -> some View {
        if settings.playerStyle == .immersive {
            GeometryReader { proxy in
                ArtworkView(artworkID: track.artworkID, seed: track.album + track.artist, radius: 0)
                    .frame(width: max(proxy.size.width, proxy.size.height), height: max(proxy.size.width, proxy.size.height))
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                    .id(track.id)
                    .transition(.opacity)
                LinearGradient(stops: [.init(color: .black.opacity(0.45), location: 0), .init(color: .clear, location: 0.3),
                                       .init(color: .black.opacity(0.8), location: 0.62), .init(color: .black.opacity(0.96), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .animation(.easeInOut(duration: 0.6), value: track.id)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .gesture(artworkDrag)
            .onTapGesture(count: 2) { favorite() }
        } else {
            AmbientBackground(artworkID: track.artworkID, seed: track.album + track.artist,
                              intensity: settings.effectIntensity, animated: player.isPlaying && scenePhase == .active && panel == nil)
        }
    }

    private func content(_ track: Track) -> some View {
        VStack(spacing: 0) {
            header
            switch settings.playerStyle {
            case .classic:
                Spacer(minLength: 12)
                artwork(track)
                Spacer(minLength: 12)
            case .immersive:
                Spacer(minLength: 12).allowsHitTesting(false)
            case .visualizer:
                Spacer(minLength: 12)
                VisualizerView()
                    .contentShape(Rectangle())
                    .gesture(artworkDrag)
                    .onTapGesture(count: 2) { favorite() }
                Spacer(minLength: 12)
            }
            VStack(spacing: 14) {
                titleRow(track)
                ScrubBar()
                TransportControls()
                if settings.playerStyle != .immersive {
                    HStack(spacing: 10) {
                        Image(systemName: "speaker.fill")
                        VolumeSlider().frame(height: 28)
                        Image(systemName: "speaker.wave.3.fill")
                    }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                }
                bottomBar
                Text(status(track))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 8)
        .overlay(alignment: .top) {
            if let message = player.errorMessage {
                Text(message).font(.footnote).padding(10).glassEffect().padding(.top, 60)
            }
        }
    }

    private var header: some View {
        @Bindable var settings = settings
        return HStack {
            GlassIconButton(symbol: "chevron.down", label: L("Close"), size: 40) { dismiss() }
                .accessibilityIdentifier("closePlayer")
            Spacer()
            Menu {
                Picker(L("Now Playing Style"), selection: $settings.playerStyle) {
                    Label(L("Classic"), systemImage: "square").tag(PlayerStyle.classic)
                    Label(L("Immersive"), systemImage: "rectangle.portrait.fill").tag(PlayerStyle.immersive)
                    Label(L("Visualizer"), systemImage: "waveform").tag(PlayerStyle.visualizer)
                }
                .pickerStyle(.inline)
                if let track = player.current { TrackMenu(track: track) }
                SleepTimerMenu()
                Menu(L("Playback Speed"), systemImage: "speedometer") {
                    ForEach([0.75, 1, 1.25, 1.5, 2], id: \.self) { rate in
                        Button("\(rate.formatted())×") {
                            settings.playbackRate = rate
                            player.applyAudioSettings()
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 40, height: 40).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(L("Options"))
            .accessibilityIdentifier("playerMenu")
        }
        .padding(.top, 8)
    }

    private func artwork(_ track: Track) -> some View {
        ArtworkView(artworkID: track.artworkID, seed: track.album + track.artist, radius: 12)
            .id(track.id)
            .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity), removal: .opacity))
            .shadow(color: .black.opacity(0.5), radius: 30, y: 18)
            .scaleEffect(player.isPlaying ? 1 : 0.84)
            .offset(x: dragX)
            .rotationEffect(.degrees(Double(dragX) / 40))
            .overlay {
                Image(systemName: "heart.fill")
                    .font(.system(size: 80))
                    .phaseAnimator([false, true, false], trigger: heart) { view, show in
                        view.opacity(show ? 0.95 : 0).scaleEffect(show ? 1 : 0.4)
                    } animation: { _ in .bouncy(duration: 0.35) }
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { favorite() }
            .gesture(artworkDrag)
            .contextMenu { TrackMenu(track: track) }
            .animation(.spring(duration: 0.55, bounce: 0.3), value: track.id)
            .animation(.spring(duration: 0.5, bounce: 0.35), value: player.isPlaying)
            .frame(maxWidth: 420)
            .accessibilityIdentifier("artwork")
    }

    private var artworkDrag: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                if abs(value.translation.width) > abs(value.translation.height) { dragX = value.translation.width * 0.7 }
            }
            .onEnded { value in
                let t = value.translation
                if abs(t.width) > abs(t.height) {
                    if t.width < -70 { player.next() } else if t.width > 70 { player.previous() }
                } else if t.height < -60 {
                    panel = .queue
                } else if t.height > 80 {
                    dismiss()
                }
                withAnimation(.bouncy) { dragX = 0 }
            }
    }

    private func titleRow(_ track: Track) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title).font(.display(.title3)).lineLimit(1).accessibilityIdentifier("trackTitle")
                Text(track.displayArtist).font(.title3).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            .contentTransition(.opacity)
            Spacer()
            Button { favorite(toggle: true) } label: {
                Image(systemName: track.isFavorite ? "heart.fill" : "heart")
                    .font(.title2)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: track.isFavorite)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(track.isFavorite ? Theme.love : Color.white)
            .accessibilityLabel(track.isFavorite ? L("Remove from Favorites") : L("Add to Favorites"))
        }
        .sensoryFeedback(.success, trigger: track.isFavorite) { old, new in !old && new }
    }

    private var bottomBar: some View {
        HStack {
            bar("quote.bubble", L("Lyrics")) { panel = .lyrics }
            Spacer()
            bar("slider.vertical.3", L("Equalizer")) { panel = .equalizer }
            Spacer()
            AirPlayButton().frame(width: 44, height: 44).accessibilityLabel("AirPlay")
            Spacer()
            bar("list.bullet", L("Queue")) { panel = .queue }
        }
        .padding(.horizontal, 14)
    }

    private func bar(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.75))
        .accessibilityLabel(label)
    }

    private func status(_ track: Track) -> String {
        if let remaining = player.sleepRemaining { return "\(L("Sleep Timer")): \(TimeText.format(remaining))" }
        if player.sleepAtTrackEnd { return "\(L("Sleep Timer")): \(L("End of Track"))" }
        return track.qualityDescription
    }

    private func favorite(toggle: Bool = false) {
        guard let track = player.current else { return }
        // Double tap only adds; the heart button toggles.
        if toggle || !track.isFavorite { player.toggleFavorite() }
        if !toggle { heart += 1 }
    }
}

/// Bars driven by the FFT of the audio being played.
struct VisualizerView: View {
    @Environment(\.accent) private var accent
    @Environment(PlayerController.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let bands = player.spectrum.bands
        Canvas { context, size in
            let count = bands.count
            let step = size.width / CGFloat(count)
            for (i, value) in bands.enumerated() {
                let height = max(4, CGFloat(value) * size.height * 0.92)
                let rect = CGRect(x: CGFloat(i) * step + step * 0.18, y: (size.height - height) / 2, width: step * 0.64, height: height)
                // Louder bands turn lighter.
                context.fill(Path(roundedRect: rect, cornerRadius: step * 0.32), with: .color(accent.mix(with: .white, by: Double(value) * 0.6)))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 420)
        .onAppear { if !reduceMotion { player.startVisualizer() } }
        .onDisappear { player.stopVisualizer() }
        .accessibilityLabel(L("Visualizer"))
    }
}

struct QueueView: View {
    @Environment(PlayerController.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let current = player.current {
                    Section(L("Now Playing")) { TrackRow(track: current).listRowBackground(Color.clear) }
                }
                Section(L("Up Next")) {
                    let upcoming = Array(player.queue.upNext.enumerated())
                    ForEach(upcoming, id: \.offset) { item in
                        if let track = library.track(item.element) {
                            Button { player.jump(toUpNext: item.offset) } label: { TrackRow(track: track) }
                                .buttonStyle(.plain)
                                .listRowBackground(Color.clear)
                        }
                    }
                    .onMove { player.moveUpNext(from: $0, to: $1) }
                    .onDelete { player.removeUpNext(at: $0) }
                    if upcoming.isEmpty { Text(L("The queue is empty.")).foregroundStyle(.secondary).listRowBackground(Color.clear) }
                }
            }
            .listStyle(.plain)
            .navigationTitle(L("Queue"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Close")) { dismiss() }.accessibilityIdentifier("closeSheet") }
                ToolbarItem(placement: .primaryAction) { EditButton() }
            }
        }
    }
}
