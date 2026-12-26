import CryptoKit
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Covers are stored once per content hash and decoded only at the size that is shown.
enum ArtworkStore {
    nonisolated(unsafe) private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 80 * 1024 * 1024
        return c
    }()

    static func url(for id: String) -> URL { Storage.artwork.appendingPathComponent(id + ".jpg") }

    /// Saves (downscaled to 1400 px) and returns the artwork id.
    static func save(_ data: Data) -> String? {
        let id = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
        let target = url(for: id)
        if FileManager.default.fileExists(atPath: target.path) { return id }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = thumbnail(source, maxPixels: 1400),
              let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? id : nil
    }

    static func cached(_ id: String, pixels: Int) -> UIImage? { cache.object(forKey: "\(id)-\(pixels)" as NSString) }

    static func image(_ id: String, pixels: Int) -> UIImage? {
        if let hit = cached(id, pixels: pixels) { return hit }
        guard let source = CGImageSourceCreateWithURL(url(for: id) as CFURL, nil),
              let cg = thumbnail(source, maxPixels: pixels) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: "\(id)-\(pixels)" as NSString, cost: cg.bytesPerRow * cg.height)
        return image
    }

    static func delete(_ id: String) {
        try? FileManager.default.removeItem(at: url(for: id))
    }

    private static func thumbnail(_ source: CGImageSource, maxPixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }

    /// Three prominent, reasonably saturated colours as RGB triples.
    static func palette(_ id: String) -> [SIMD3<Double>] {
        guard let cg = image(id, pixels: 64)?.cgImage else { return [] }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }
        var buckets: [Int: (SIMD3<Double>, Double, Double)] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let c = SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / 255
            let hi = c.max(), lo = c.min()
            let weight = 0.15 + (hi > 0 ? (hi - lo) / hi : 0) * hi
            let key = Int(c.x * 3.99) << 4 | Int(c.y * 3.99) << 2 | Int(c.z * 3.99)
            let old = buckets[key] ?? (.zero, 0, 0)
            buckets[key] = (old.0 + c, old.1 + 1, old.2 + weight)
        }
        return buckets.values.sorted { $0.2 > $1.2 }.prefix(3).map { $0.0 / $0.1 }
    }
}
