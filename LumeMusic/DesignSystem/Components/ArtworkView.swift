import SwiftUI

/// A cover decoded at the displayed size, or a generated LUME placeholder.
struct ArtworkView: View {
    let artworkID: String?
    let seed: String
    var size: CGFloat? = nil
    var radius: CGFloat = 12
    @State private var image: UIImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { proxy in
            let pixels = bucket(max(proxy.size.width, proxy.size.height) * scale)
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    PlaceholderArtwork(seed: seed)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .task(id: "\(artworkID ?? "")-\(pixels)") { await load(pixels: pixels) }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
    }

    private func bucket(_ pixels: CGFloat) -> Int { pixels <= 200 ? 200 : (pixels <= 500 ? 500 : 1400) }

    private func load(pixels: Int) async {
        guard let artworkID else {
            image = nil
            return
        }
        if let hit = ArtworkStore.cached(artworkID, pixels: pixels) {
            image = hit
            return
        }
        let loaded = await Task.detached(priority: .userInitiated) { ArtworkStore.image(artworkID, pixels: pixels) }.value
        if !Task.isCancelled { image = loaded }
    }
}

/// Deterministic art for tracks without a cover: a two-tone field with concentric "sound rings".
struct PlaceholderArtwork: View {
    let seed: String

    private var hash: Int { seed.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF } }

    var body: some View {
        // Violet through pink, so generated covers match the app.
        let hue = 0.69 + Double(hash % 100) / 100 * 0.2
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                LinearGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.55),
                                        Color(hue: (hue + 0.1).truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: 0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                ForEach(1..<5) { ring in
                    Circle()
                        .strokeBorder(.white.opacity(0.16 - Double(ring) * 0.025), lineWidth: max(1, side * 0.008))
                        .frame(width: side * (0.3 + CGFloat(ring) * 0.22))
                        .offset(x: side * CGFloat(hash % 7 - 3) * 0.04, y: side * 0.12)
                }
                Image(systemName: "waveform")
                    .font(.system(size: side * 0.26, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }
}
