import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    init(rgb: SIMD3<Double>) { self.init(red: rgb.x, green: rgb.y, blue: rgb.z) }

    fileprivate static func adaptive(dark: String, light: String) -> Color {
        Color(uiColor: UIColor { traits in UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light)) })
    }
}

extension EnvironmentValues {
    /// The colour chosen in Settings; set once at the root and inherited by sheets.
    @Entry var accent: Color = Color(hex: "A78BFA")
}

/// Violet is the brand colour, pink is its partner in every gradient.
enum Theme {
    static let background = Color.adaptive(dark: "0C0716", light: "F7F4FF")
    static let surface = Color.adaptive(dark: "1A1229", light: "FFFFFF")
    static let secondaryText = Color.adaptive(dark: "B3AAC6", light: "665C7A")
    static let secondaryAccent = Color(hex: "F472B6")
    static let accentChoices = ["A78BFA", "C084FC", "818CF8", "F472B6", "FB923C", "67E8F9"]
    static let cardRadius: CGFloat = 18

    /// Accent to pink, for thin strokes, bars and progress.
    static func gradient(_ accent: Color) -> LinearGradient {
        LinearGradient(colors: [accent, secondaryAccent], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// A deeper version for surfaces that carry white text or symbols.
    static func fill(_ accent: Color) -> LinearGradient {
        LinearGradient(colors: [accent.mix(with: .black, by: 0.25), secondaryAccent.mix(with: .black, by: 0.2)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Soft violet and pink light behind scrolling content, so that glass has something to refract.
private struct AuroraBackground: View {
    @Environment(\.accent) private var accent
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            Theme.background
            if !reduceTransparency {
                let strength = scheme == .dark ? 1.0 : 0.6
                MeshGradient(width: 3, height: 3, points: [
                    [0, 0], [0.55, 0], [1, 0],
                    [0, 0.38], [0.6, 0.3], [1, 0.45],
                    [0, 1], [0.45, 1], [1, 1],
                ], colors: [
                    accent.opacity(0.42 * strength), accent.opacity(0.22 * strength), Theme.secondaryAccent.opacity(0.3 * strength),
                    accent.opacity(0.12 * strength), .clear, Theme.secondaryAccent.opacity(0.08 * strength),
                    .clear, accent.opacity(0.08 * strength), Theme.secondaryAccent.opacity(0.16 * strength),
                ])
            }
        }
        .ignoresSafeArea()
    }
}

/// The main call to action: a violet to pink capsule under clear glass.
struct BrandButtonStyle: ButtonStyle {
    @Environment(\.accent) private var accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(Theme.fill(accent), in: .capsule)
            .glassEffect(.clear.interactive(), in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
    }
}

extension ButtonStyle where Self == BrandButtonStyle {
    static var brand: BrandButtonStyle { BrandButtonStyle() }
}

extension View {
    func screenBackground() -> some View {
        scrollContentBackground(.hidden)
            .background { AuroraBackground() }
    }
}

enum TimeText {
    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(max(seconds, 0).rounded(.down))
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
