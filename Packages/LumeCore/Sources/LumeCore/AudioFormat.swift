import Foundation

/// Audio container/codec family. Detection is by content, never by extension alone.
public enum AudioFormat: String, Codable, CaseIterable, Sendable {
    case mp3, flac, wav, aac, m4a, aiff, caf, oggVorbis, oggOpus

    public static let supportedExtensions: Set<String> = [
        "mp3", "flac", "wav", "wave", "aac", "m4a", "m4b", "alac", "aif", "aiff", "aifc", "caf", "ogg", "oga", "opus",
    ]

    /// Formats AVAudioFile cannot open directly; they are converted before playback.
    public var needsConversion: Bool { self == .oggVorbis || self == .oggOpus }

    public var displayName: String {
        switch self {
        case .mp3: return "MP3"
        case .flac: return "FLAC"
        case .wav: return "WAV"
        case .aac: return "AAC"
        case .m4a: return "M4A"
        case .aiff: return "AIFF"
        case .caf: return "CAF"
        case .oggVorbis: return "OGG"
        case .oggOpus: return "OPUS"
        }
    }

    public var preferredExtension: String {
        switch self {
        case .oggVorbis: return "ogg"
        case .oggOpus: return "opus"
        case .aiff: return "aif"
        default: return rawValue
        }
    }

    /// Identifies a file from its first bytes. Pass at least 64 bytes when available.
    public static func sniff(_ header: Data) -> AudioFormat? {
        let b = [UInt8](header.prefix(64))
        func tag(_ offset: Int, _ text: String) -> Bool {
            let t = Array(text.utf8)
            guard b.count >= offset + t.count else { return false }
            return Array(b[offset..<offset + t.count]) == t
        }
        if tag(0, "fLaC") { return .flac }
        if tag(0, "RIFF") && tag(8, "WAVE") { return .wav }
        if tag(0, "FORM") && (tag(8, "AIFF") || tag(8, "AIFC")) { return .aiff }
        if tag(0, "caff") { return .caf }
        if tag(4, "ftyp") { return .m4a }
        if tag(0, "OggS") {
            guard b.count > 27 else { return nil }
            let payload = 27 + Int(b[26])
            if tag(payload, "OpusHead") { return .oggOpus }
            if b.count > payload && b[payload] == 1 && tag(payload + 1, "vorbis") { return .oggVorbis }
            return nil
        }
        if tag(0, "ID3") { return .mp3 }
        if b.count >= 2 && b[0] == 0xFF {
            if b[1] & 0xF6 == 0xF0 { return .aac }  // ADTS
            // MPEG audio frame sync with a valid layer.
            if b[1] & 0xE0 == 0xE0 && b[1] & 0x06 != 0 { return .mp3 }
        }
        return nil
    }

    public static func sniff(fileAt url: URL) -> AudioFormat? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 64) else { return nil }
        return sniff(head)
    }
}
