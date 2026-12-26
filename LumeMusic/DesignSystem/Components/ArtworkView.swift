import SwiftUI

/// A cover decoded at the displayed size, or a generated LUME placeholder.
struct ArtworkView: View {
    let artworkID: String?
    let seed: String
    var size: CGFloat? = nil
    var radius: CGFloat = Theme.artworkRadius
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

/// Art for tracks without a cover: a few bars of their own, on a neutral tile.
struct PlaceholderArtwork: View {
    let seed: String

    private var bars: [Float] {
        var state = seed.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        return (0..<7).map { _ in
            state = (state &* 1_103_515_245 &+ 12_345) & 0x7FFF_FFFF
            return 0.2 + Float((state >> 16) % 80) / 100
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Theme.surface
                WaveformBars(peaks: bars, played: .secondary, rest: Color.secondary.opacity(0.7))
                    .frame(width: side * 0.5, height: side * 0.42)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}
