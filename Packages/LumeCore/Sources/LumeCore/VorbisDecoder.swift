import CStbVorbis
import Foundation

/// Streaming Ogg Vorbis to interleaved Float32.
public final class VorbisDecoder {
    private let handle: OpaquePointer
    public let channels: Int
    public let sampleRate: Int
    public let frameCount: Int

    public init(url: URL) throws {
        guard let h = lume_vorbis_open(url.path) else { throw OggError.unsupported("not a Vorbis stream") }
        handle = h
        channels = Int(lume_vorbis_channels(h))
        sampleRate = Int(lume_vorbis_sample_rate(h))
        frameCount = Int(lume_vorbis_length_frames(h))
    }

    deinit { lume_vorbis_close(handle) }

    /// Returns the number of frames written into `buffer` (capacity: maxFrames * channels).
    public func read(into buffer: UnsafeMutablePointer<Float>, maxFrames: Int) -> Int {
        Int(lume_vorbis_read(handle, buffer, Int32(maxFrames)))
    }
}
