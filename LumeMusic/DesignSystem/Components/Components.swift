import SwiftUI

/// A section title; the whole title opens the section.
struct SectionHeader<Destination: Hashable>: View {
    let title: String
    var destination: Destination?

    var body: some View {
        Group {
            if let destination {
                NavigationLink(value: destination) {
                    HStack(spacing: 6) {
                        Text(title).font(.display(.title3))
                        Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundStyle(Theme.secondaryText)
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text(title).font(.display(.title3))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(selection == value ? .regular.tint(accent).interactive() : .regular.interactive(), in: .capsule)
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
        HStack(spacing: 12) {
            button(L("Play"), "play.fill", action: play)
            button(L("Shuffle"), "shuffle", action: shuffle)
        }
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }
}
