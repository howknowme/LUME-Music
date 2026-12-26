import SwiftUI

struct SectionHeader<Destination: Hashable>: View {
    let title: String
    var destination: Destination?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title2.bold())
            Spacer()
            if let destination {
                NavigationLink(value: destination) {
                    Text(L("See All")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .padding(.horizontal, 20)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Capsule filters that merge as one glass surface.
struct GlassChips<Value: Hashable & Sendable>: View {
    @Environment(\.accent) private var accent
    let values: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    @Namespace private var namespace

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(values, id: \.self) { value in
                        Button {
                            withAnimation(.bouncy(duration: 0.35)) { selection = value }
                        } label: {
                            Text(title(value))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(selection == value ? Color.white : Color.primary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(selection == value ? .regular.tint(accent.mix(with: .black, by: 0.25)).interactive() : .regular.interactive(), in: .capsule)
                        .glassEffectID(value, in: namespace)
                        .accessibilityAddTraits(selection == value ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Round glass button used across the player.
struct GlassIconButton: View {
    @Environment(\.accent) private var accent
    let symbol: String
    let label: String
    var size: CGFloat = 44
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn ? accent : Color.primary)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct PlayShuffleButtons: View {
    let play: () -> Void
    let shuffle: () -> Void

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button(action: play) {
                    Label(L("Play"), systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.brand)
                Button(action: shuffle) {
                    Label(L("Shuffle"), systemImage: "shuffle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
            .controlSize(.large)
            .font(.headline)
        }
    }
}
