import SwiftUI

/// Slowly drifting colour field derived from the current cover.
struct AmbientBackground: View {
    let artworkID: String?
    let seed: String
    var intensity: Double = 1
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var colors: [Color] = []

    var body: some View {
        ZStack {
            Color(hex: "0C0716")
            if !reduceTransparency {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !animated)) { timeline in
                    mesh(time: timeline.date.timeIntervalSinceReferenceDate / 7)
                }
                .opacity(0.45 + 0.45 * intensity)
            }
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .task(id: artworkID ?? seed) {
            let next = await Self.colors(artworkID: artworkID, seed: seed)
            withAnimation(.easeInOut(duration: 0.9)) { colors = next }
        }
    }

    private func mesh(time: Double) -> some View {
        let c = colors.count == 3 ? colors : [Color(hex: "4C1D95"), Color(hex: "831843"), Color(hex: "1E1038")]
        let dx = Float(sin(time) * 0.18), dy = Float(cos(time * 0.8) * 0.16)
        return MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.5 + dx, 0], [1, 0],
            [0, 0.5 - dy], [0.5 + dy, 0.5 + dx], [1, 0.5 + dy],
            [0, 1], [0.5 - dx, 1], [1, 1],
        ], colors: [c[0], c[1], c[0], c[2], c[0], c[1], c[1], c[2], c[2]])
    }

    private static func colors(artworkID: String?, seed: String) async -> [Color] {
        if let artworkID {
            let palette = await Task.detached { ArtworkStore.palette(artworkID) }.value
            if !palette.isEmpty {
                return (0..<3).map { i in
                    let rgb = palette[i % palette.count]
                    // Keep white text readable over bright covers.
                    let limit = min(1, 0.55 / max(rgb.max(), 0.01))
                    // A touch of violet keeps every cover in the same family.
                    return Color(rgb: rgb * limit).mix(with: Color(hex: "4C1D95"), by: 0.3)
                }
            }
        }
        let hue = Double(seed.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF } % 360) / 360
        return [0, 0.1, 0.18].map { Color(hue: 0.72 + hue * 0.08 + $0, saturation: 0.7, brightness: 0.42) }
    }
}
