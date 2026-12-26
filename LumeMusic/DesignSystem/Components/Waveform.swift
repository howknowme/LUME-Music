import Accelerate
import AVFoundation
import LumeCore
import SwiftUI

/// The real outline of a file: something a player can only draw when the file is yours.
actor WaveformStore {
    static let shared = WaveformStore()
    static let count = 72
    private var cache: [UUID: [Float]] = [:]

    func peaks(source: URL, format: AudioFormat, id: UUID) async -> [Float] {
        if let hit = cache[id] { return hit }
        let stored = Storage.waveforms.appendingPathComponent(id.uuidString)
        if let data = try? Data(contentsOf: stored), data.count == Self.count {
            let values = data.map { Float($0) / 255 }
            cache[id] = values
            return values
        }
        guard let url = try? await AudioConverter.shared.playableURL(source: source, format: format, id: id),
              let values = Self.measure(url) else { return [] }
        cache[id] = values
        try? Data(values.map { UInt8($0 * 255) }).write(to: stored, options: .atomic)
        return values
    }

    /// Loudness of `count` equal slices, relative to the loudest one.
    private static func measure(_ url: URL) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 32768) else { return nil }
        var sums = [Double](repeating: 0, count: count)
        var frames = [Double](repeating: 0, count: count)
        var position: AVAudioFramePosition = 0
        while position < file.length {
            guard (try? file.read(into: buffer)) != nil, buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            let length = Int(buffer.frameLength)
            var start = 0
            while start < length {
                let n = min(1024, length - start)
                var meanSquare: Float = 0
                vDSP_measqv(data[0] + start, 1, &meanSquare, vDSP_Length(n))
                let bar = min(Int((position + AVAudioFramePosition(start)) * AVAudioFramePosition(count) / file.length), count - 1)
                sums[bar] += Double(meanSquare) * Double(n)
                frames[bar] += Double(n)
                start += n
            }
            position += AVAudioFramePosition(length)
        }
        let rms = zip(sums, frames).map { $1 > 0 ? Float(($0 / $1).squareRoot()) : 0 }
        guard let loudest = rms.max(), loudest > 0 else { return nil }
        // Stretch the range, or mastered music draws as a solid block.
        return rms.map { pow($0 / loudest, 1.6) }
    }
}

/// Rounded bars, coloured up to `progress`.
struct WaveformBars: View, Animatable {
    let peaks: [Float]
    var progress: Double = 0
    var played: Color
    var rest: Color

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            // A flat line of dots until the file has been measured.
            let values = peaks.isEmpty ? [Float](repeating: 0, count: WaveformStore.count) : peaks
            let step = size.width / CGFloat(values.count)
            let width = max(step * 0.58, 1)
            for (i, value) in values.enumerated() {
                let height = max(width, CGFloat(value) * size.height)
                let rect = CGRect(x: CGFloat(i) * step + (step - width) / 2, y: (size.height - height) / 2, width: width, height: height)
                let isPlayed = (Double(i) + 0.5) / Double(values.count) <= progress
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(isPlayed ? played : rest))
            }
        }
    }
}

/// The bars of one track, measured in the background.
struct TrackWaveform: View {
    let track: Track
    var progress: Double
    var played: Color
    var rest: Color
    @State private var peaks: [Float] = []

    var body: some View {
        WaveformBars(peaks: peaks, progress: progress, played: played, rest: rest)
            .task(id: track.id) {
                peaks = []
                peaks = await WaveformStore.shared.peaks(source: track.url, format: track.audioFormat, id: track.id)
            }
            .accessibilityHidden(true)
    }
}
