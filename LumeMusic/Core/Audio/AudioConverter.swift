import AVFoundation
import LumeCore

/// Produces a file AVAudioFile can play. Ogg formats are converted into a purgeable cache;
/// the imported original is never touched.
actor AudioConverter {
    static let shared = AudioConverter()

    func playableURL(source: URL, format: AudioFormat, id: UUID) throws -> URL {
        guard format.needsConversion else { return source }
        let target = Storage.decoded.appendingPathComponent(id.uuidString + ".caf")
        if FileManager.default.fileExists(atPath: target.path) { return target }
        let partial = Storage.decoded.appendingPathComponent(id.uuidString + ".partial.caf")
        try? FileManager.default.removeItem(at: partial)
        if format == .oggOpus {
            try OpusRemuxer.remux(source: source, destination: partial)
        } else {
            try decodeVorbis(source: source, destination: partial)
        }
        try FileManager.default.moveItem(at: partial, to: target)
        return target
    }

    private func decodeVorbis(source: URL, destination: URL) throws {
        let decoder = try VorbisDecoder(url: source)
        let channels = decoder.channels
        guard (1...2).contains(channels),
              let format = AVAudioFormat(standardFormatWithSampleRate: Double(decoder.sampleRate), channels: AVAudioChannelCount(channels)),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192),
              let data = buffer.floatChannelData else { throw MetadataError.unreadable }
        let output = try AVAudioFile(forWriting: destination, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Double(decoder.sampleRate), AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        var interleaved = [Float](repeating: 0, count: 8192 * channels)
        while true {
            let frames = interleaved.withUnsafeMutableBufferPointer { decoder.read(into: $0.baseAddress!, maxFrames: 8192) }
            if frames == 0 { break }
            for channel in 0..<channels {
                for frame in 0..<frames { data[channel][frame] = interleaved[frame * channels + channel] }
            }
            buffer.frameLength = AVAudioFrameCount(frames)
            try output.write(from: buffer)
        }
    }

    /// RMS loudness estimate used when a file carries no ReplayGain tag.
    func estimatedGain(url: URL) -> Double? {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16384) else { return nil }
        var sum = 0.0, count = 0.0
        // Sample eight windows spread over the track.
        for window in 0..<8 {
            file.framePosition = file.length * AVAudioFramePosition(window) / 8
            guard (try? file.read(into: buffer)) != nil, let data = buffer.floatChannelData else { continue }
            for i in 0..<Int(buffer.frameLength) {
                let v = Double(data[0][i])
                sum += v * v
            }
            count += Double(buffer.frameLength)
        }
        return count > 0 ? ReplayGain.estimatedGain(rms: (sum / count).squareRoot()) : nil
    }
}
