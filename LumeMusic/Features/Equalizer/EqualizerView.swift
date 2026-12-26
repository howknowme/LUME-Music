import LumeCore
import SwiftUI

struct EqualizerView: View {
    @Environment(\.accent) private var accent
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false
    @State private var presetName = ""

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Toggle(L("Equalizer"), isOn: $settings.eqEnabled).font(.headline)
                    EQCurve()
                        .frame(height: 260)
                        .padding(14)
                        .glassEffect(.regular, in: .rect(cornerRadius: 26))
                        .opacity(settings.eqEnabled ? 1 : 0.45)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(Equalizer.presets + settings.customPresets) { preset in
                                Button(presetLabel(preset.name)) { apply(preset) }
                                    .buttonStyle(.glass)
                                    .tint(settings.eqPresetName == preset.name ? accent : nil)
                                    .contextMenu {
                                        if settings.customPresets.contains(preset) {
                                            Button(L("Delete"), role: .destructive) { settings.customPresets.removeAll { $0 == preset } }
                                        }
                                    }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .scrollIndicators(.hidden)
                    VStack(alignment: .leading) {
                        LabeledContent("Preamp", value: String(format: "%+.1f dB", settings.eqPreamp))
                        Slider(value: $settings.eqPreamp, in: -12...12, step: 0.5)
                    }
                    Toggle(L("Automatic clipping protection"), isOn: $settings.eqAutoHeadroom)
                    Text(L("Hold to compare with the equalizer off."))
                        .font(.footnote).foregroundStyle(.secondary)
                    CompareButton()
                    HStack {
                        Button(L("Reset")) { apply(Equalizer.presets[0]) }.buttonStyle(.glass)
                        Button(L("Save Preset")) { naming = true }.buttonStyle(.brand)
                    }
                    .controlSize(.large)
                }
                .padding(20)
            }
            .screenBackground()
            .navigationTitle(L("Equalizer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
            .alert(L("Save Preset"), isPresented: $naming) {
                TextField(L("Name"), text: $presetName)
                Button(L("Save")) {
                    let name = presetName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty, !Equalizer.presets.contains(where: { $0.name == name }) else { return }
                    settings.customPresets.removeAll { $0.name == name }
                    settings.customPresets.append(EQPreset(name: name, gains: settings.eqGains, preamp: settings.eqPreamp))
                    settings.eqPresetName = name
                    presetName = ""
                }
                Button(L("Cancel"), role: .cancel) {}
            }
            .onChange(of: settings.eqEnabled) { player.applyAudioSettings() }
            .onChange(of: settings.eqGains) { player.applyAudioSettings() }
            .onChange(of: settings.eqPreamp) { player.applyAudioSettings() }
            .onChange(of: settings.eqAutoHeadroom) { player.applyAudioSettings() }
        }
    }

    private func presetLabel(_ name: String) -> String { name == "Flat" ? L("Flat") : name }

    private func apply(_ preset: EQPreset) {
        settings.eqGains = preset.gains
        settings.eqPreamp = preset.preamp
        settings.eqPresetName = preset.name
        settings.eqEnabled = true
    }
}

/// Momentary bypass for an instant A/B comparison.
private struct CompareButton: View {
    @Environment(\.accent) private var accent
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerController.self) private var player
    @GestureState private var holding = false
    @State private var wasEnabled = false

    var body: some View {
        Text("A / B")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .glassEffect(holding ? .regular.tint(accent) : .regular.interactive(), in: .capsule)
            .gesture(DragGesture(minimumDistance: 0).updating($holding) { _, state, _ in state = true })
            .onChange(of: holding) { _, pressed in
                if pressed {
                    wasEnabled = settings.eqEnabled
                    settings.eqEnabled = false
                } else {
                    settings.eqEnabled = wasEnabled
                }
                player.applyAudioSettings()
            }
            .accessibilityAddTraits(.isButton)
    }
}

/// Ten draggable points joined by a smooth response curve.
private struct EQCurve: View {
    @Environment(\.accent) private var accent
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let size = proxy.size
                let column = size.width / 10
                let points = settings.eqGains.enumerated().map { i, gain in
                    CGPoint(x: column * (CGFloat(i) + 0.5), y: size.height / 2 - CGFloat(gain) / 12 * (size.height / 2 - 12))
                }
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: size.height / 2))
                        p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                    }
                    .stroke(.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    ForEach(0..<10, id: \.self) { i in
                        Capsule().fill(.secondary.opacity(0.18)).frame(width: 3).position(x: column * (CGFloat(i) + 0.5), y: size.height / 2)
                    }
                    curve(points)
                        .stroke(LinearGradient(colors: [accent, Theme.secondaryAccent], startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    ForEach(0..<points.count, id: \.self) { i in
                        Circle()
                            .fill(.white)
                            .frame(width: 18, height: 18)
                            .shadow(color: accent, radius: 6)
                            .position(points[i])
                            .accessibilityElement()
                            .accessibilityLabel("\(Int(Equalizer.frequencies[i])) Hz")
                            .accessibilityValue(String(format: "%+.0f dB", settings.eqGains[i]))
                            .accessibilityAdjustableAction { direction in
                                settings.eqGains[i] = min(max(settings.eqGains[i] + (direction == .increment ? 1 : -1), -12), 12)
                            }
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    let index = min(max(Int(value.location.x / column), 0), 9)
                    let gain = Float((size.height / 2 - value.location.y) / (size.height / 2 - 12) * 12)
                    var gains = settings.eqGains
                    gains[index] = min(max((gain * 2).rounded() / 2, -12), 12)
                    if gains != settings.eqGains {
                        settings.eqGains = gains
                        settings.eqPresetName = ""
                        settings.eqEnabled = true
                    }
                })
                .sensoryFeedback(.selection, trigger: settings.eqGains)
            }
            HStack(spacing: 0) {
                ForEach(Equalizer.frequencies, id: \.self) { f in
                    Text(f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func curve(_ points: [CGPoint]) -> Path {
        Path { p in
            guard let first = points.first else { return }
            p.move(to: first)
            for i in 1..<points.count {
                let a = points[i - 1], b = points[i]
                let mid = (a.x + b.x) / 2
                p.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
            }
        }
    }
}
