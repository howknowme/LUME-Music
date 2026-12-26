import Foundation

public struct EQPreset: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var name: String
    public var gains: [Float]
    public var preamp: Float
    public var id: String { name }

    public init(name: String, gains: [Float], preamp: Float = 0) {
        self.name = name
        self.gains = Equalizer.clamp(gains)
        self.preamp = min(max(preamp, -12), 12)
    }
}

public enum Equalizer {
    public static let frequencies: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let range: ClosedRange<Float> = -12...12

    public static func clamp(_ gains: [Float]) -> [Float] {
        (0..<frequencies.count).map { i in
            i < gains.count ? min(max(gains[i], range.lowerBound), range.upperBound) : 0
        }
    }

    /// Preamp actually applied: boosts are compensated so the chain keeps headroom.
    public static func effectivePreamp(gains: [Float], preamp: Float, autoHeadroom: Bool) -> Float {
        guard autoHeadroom else { return preamp }
        return preamp - max(0, gains.max() ?? 0) * 0.6
    }

    public static let presets: [EQPreset] = [
        EQPreset(name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Bass Boost", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Deep Bass", gains: [9, 7, 4, 1, -1, -1, 0, 0, 0, 0]),
        EQPreset(name: "Hip-Hop", gains: [5, 4, 2, 3, -1, -1, 1, 0, 2, 3]),
        EQPreset(name: "Phonk", gains: [8, 7, 4, 0, -2, -1, 1, 3, 4, 3]),
        EQPreset(name: "Electronic", gains: [5, 4, 1, 0, -2, 2, 1, 2, 4, 5]),
        EQPreset(name: "Rock", gains: [5, 4, 3, 1, -1, -1, 1, 3, 4, 4]),
        EQPreset(name: "Pop", gains: [-1, 0, 2, 4, 4, 3, 1, 0, -1, -1]),
        EQPreset(name: "Vocal", gains: [-3, -3, -2, 1, 3, 4, 4, 2, 0, -1]),
        EQPreset(name: "Classical", gains: [4, 3, 2, 1, -1, -1, 0, 2, 3, 3]),
        EQPreset(name: "Night", gains: [-4, -3, -1, 0, 2, 2, 1, 0, -2, -4]),
        EQPreset(name: "Acoustic", gains: [4, 4, 3, 1, 1, 1, 3, 3, 3, 2]),
    ]
}
