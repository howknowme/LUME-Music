import AVKit
import LumeCore
import MediaPlayer
import SwiftUI

/// Draggable progress bar that only seeks when the finger lifts.
struct ScrubBar: View {
    @Environment(\.accent) private var accent
    @Environment(PlayerController.self) private var player
    @State private var scrubbing: Double?

    var body: some View {
        let duration = max(player.duration, 0.01)
        let value = scrubbing ?? min(player.position, duration)
        VStack(spacing: 8) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(Theme.gradient(accent)).frame(width: proxy.size.width * value / duration)
                }
                .frame(height: scrubbing == nil ? 6 : 12)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(DragGesture(minimumDistance: 0)
                    .onChanged { scrubbing = min(max($0.location.x / proxy.size.width, 0), 1) * duration }
                    .onEnded { _ in
                        if let scrubbing { player.seek(to: scrubbing) }
                        scrubbing = nil
                    })
            }
            .frame(height: 24)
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
            GlassEffectContainer(spacing: 18) {
                HStack(spacing: 18) {
                    GlassIconButton(symbol: "backward.fill", label: L("Previous"), size: 58) {
                        taps += 1
                        player.previous()
                    }
                    Button {
                        taps += 1
                        player.toggle()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 32, weight: .bold))
                            .contentTransition(.symbolEffect(.replace.downUp))
                            .frame(width: 80, height: 80)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .background(Theme.fill(accent), in: .circle)
                    .glassEffect(.clear.interactive(), in: .circle)
                    .shadow(color: accent.opacity(0.55), radius: 18, y: 6)
                    .accessibilityLabel(player.isPlaying ? L("Pause") : L("Play"))
                    .accessibilityIdentifier("playPause")
                    GlassIconButton(symbol: "forward.fill", label: L("Next"), size: 58) {
                        taps += 1
                        player.next()
                    }
                }
            }
            Spacer()
            small(player.repeatMode == .one ? "repeat.1" : "repeat", L("Repeat"), isOn: player.repeatMode != .off) { player.cycleRepeat() }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
    }

    private func small(_ symbol: String, _ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: symbol).font(.title3.weight(.semibold)).frame(width: 36, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn ? accent : Color.white.opacity(0.65))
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
