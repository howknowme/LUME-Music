import AVKit
import LumeCore
import MediaPlayer
import SwiftUI

/// The track's own waveform; dragging it only seeks when the finger lifts.
struct ScrubBar: View {
    @Environment(\.accent) private var accent
    @Environment(PlayerController.self) private var player
    @State private var scrubbing: Double?

    var body: some View {
        let duration = max(player.duration, 0.01)
        let value = scrubbing ?? min(player.position, duration)
        VStack(spacing: 6) {
            GeometryReader { proxy in
                ZStack {
                    if let track = player.current {
                        TrackWaveform(track: track, progress: value / duration,
                                      played: accent.mix(with: .white, by: 0.25), rest: .white.opacity(0.24))
                            .frame(height: scrubbing == nil ? 40 : 52)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(DragGesture(minimumDistance: 0)
                    .onChanged { scrubbing = min(max($0.location.x / proxy.size.width, 0), 1) * duration }
                    .onEnded { _ in
                        if let scrubbing { player.seek(to: scrubbing) }
                        scrubbing = nil
                    })
            }
            .frame(height: 52)
            .animation(.snappy, value: scrubbing == nil)
            HStack {
                Text(TimeText.format(value))
                Spacer()
                Text("-" + TimeText.format(duration - value))
            }
            .font(.caption.weight(.medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.65))
        }
        .accessibilityElement()
        .accessibilityLabel(L("Playback Position"))
        .accessibilityValue(TimeText.format(value))
        .accessibilityAdjustableAction { player.seek(to: player.position + ($0 == .increment ? 10 : -10)) }
    }
}

struct TransportControls: View {
    @Environment(\.accent) private var accent
    @Environment(PlayerController.self) private var player
    @State private var taps = 0

    var body: some View {
        HStack {
            small("shuffle", L("Shuffle"), isOn: player.isShuffled) { player.toggleShuffle() }
            Spacer()
            skip("backward.fill", L("Previous")) { player.previous() }
            Spacer()
            Button {
                taps += 1
                player.toggle()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 34, weight: .bold))
                    .contentTransition(.symbolEffect(.replace.downUp))
                    .frame(width: 78, height: 78)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(player.isPlaying ? L("Pause") : L("Play"))
            .accessibilityIdentifier("playPause")
            Spacer()
            skip("forward.fill", L("Next")) { player.next() }
            Spacer()
            small(player.repeatMode == .one ? "repeat.1" : "repeat", L("Repeat"), isOn: player.repeatMode != .off) { player.cycleRepeat() }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
    }

    private func skip(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: symbol).font(.system(size: 28)).frame(width: 52, height: 60).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func small(_ symbol: String, _ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 36, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn ? accent : Color.white.opacity(0.6))
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The system volume slider; it has no effect in the Simulator.
struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.tintColor = .white
        return view
    }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(context.environment.accent)
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.activeTintColor = UIColor(context.environment.accent)
    }
}

struct SleepTimerMenu: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        Menu(L("Sleep Timer"), systemImage: "moon.zzz") {
            ForEach([5, 15, 30, 45, 60, 90], id: \.self) { minutes in
                Button(Lf("%d minutes", minutes)) { player.setSleepTimer(minutes: minutes) }
            }
            Button(L("End of Track")) { player.sleepAfterCurrentTrack() }
            if player.sleepRemaining != nil || player.sleepAtTrackEnd {
                Button(L("Turn Off"), role: .destructive) { player.setSleepTimer(minutes: nil) }
            }
        }
    }
}
