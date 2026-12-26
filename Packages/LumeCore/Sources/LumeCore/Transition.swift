import Foundation

/// How the engine hands over from one track to the next.
public enum TransitionStyle: Equatable, Sendable {
    /// Next file is appended to the same player node: sample-accurate.
    case gapless
    /// Next track starts on the second node and the volumes are ramped.
    case crossfade(seconds: Double)
    /// Next track is loaded after the current one ends.
    case sequential
}

public enum TransitionPlanner {
    public static let maxCrossfade: Double = 12

    public static func style(crossfade: Double, gapless: Bool, sameAudioFormat: Bool,
                             currentDuration: Double, nextDuration: Double) -> TransitionStyle {
        // A crossfade may use at most half of either track.
        let fade = min(max(crossfade, 0), maxCrossfade, currentDuration / 2, nextDuration / 2)
        if fade >= 0.25 { return .crossfade(seconds: fade) }
        if gapless && sameAudioFormat { return .gapless }
        return .sequential
    }

    /// Equal-power gains for fade progress in 0...1.
    public static func gains(progress: Double) -> (out: Float, in: Float) {
        let p = min(max(progress, 0), 1) * .pi / 2
        return (Float(cos(p)), Float(sin(p)))
    }
}

public enum ReplayGain {
    /// Linear gain for a ReplayGain value in dB, limited so the peak cannot clip.
    public static func linearGain(gainDB: Double, peak: Double?) -> Float {
        var linear = pow(10, min(max(gainDB, -24), 12) / 20)
        if let peak, peak > 0 { linear = min(linear, 1 / peak) }
        return Float(linear)
    }

    /// Parses strings such as "-6.54 dB".
    public static func parse(_ text: String) -> Double? {
        let cleaned = text.lowercased().replacingOccurrences(of: "db", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let v = Double(cleaned), v.isFinite else { return nil }
        return v
    }

    /// Estimated gain towards a -16 dBFS RMS target for files without tags.
    public static func estimatedGain(rms: Double) -> Double? {
        guard rms > 0.00001 else { return nil }
        return min(max(-16 - 20 * log10(rms), -12), 9)
    }
}
