import Foundation

/// Tags read directly from FLAC and Ogg files, which AVFoundation exposes poorly or not at all.
public struct EmbeddedTags: Equatable, Sendable {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var genre: String?
    public var year: Int?
    public var trackNumber: Int?
    public var lyrics: String?
    public var replayGainDB: Double?
    public var replayPeak: Double?
    public var picture: Data?
    public var sampleRate: Double?
    public var bitDepth: Int?
    public var channels: Int?
    public var duration: Double?

    public init() {}

    mutating func apply(comment: String) {
        guard let eq = comment.firstIndex(of: "=") else { return }
        let key = comment[..<eq].uppercased()
        let value = String(comment[comment.index(after: eq)...])
        guard !value.isEmpty else { return }
        switch key {
        case "TITLE": title = value
        case "ARTIST": artist = artist ?? value
        case "ALBUM": album = value
        case "GENRE": genre = value
        case "DATE", "YEAR": year = Int(value.prefix(4))
        case "TRACKNUMBER": trackNumber = Int(value.split(separator: "/").first ?? "")
        case "LYRICS", "UNSYNCEDLYRICS": lyrics = value
        case "REPLAYGAIN_TRACK_GAIN": replayGainDB = ReplayGain.parse(value)
        case "REPLAYGAIN_TRACK_PEAK": replayPeak = Double(value)
        case "R128_TRACK_GAIN":
            // Q7.8 relative to -23 LUFS; shift to the ReplayGain reference.
            if let q = Double(value) { replayGainDB = q / 256 + 5 }
        case "METADATA_BLOCK_PICTURE":
            if let block = Data(base64Encoded: value) { picture = EmbeddedTags.pictureData(fromFlacBlock: [UInt8](block)) ?? picture }
        default: break
        }
    }

    /// Vorbis comment structure shared by FLAC, Vorbis and Opus.
    mutating func applyVorbisComments(_ b: [UInt8]) {
        var at = 0
        func u32() -> Int? {
            guard at + 4 <= b.count else { return nil }
            let v = Int(b[at]) | Int(b[at + 1]) << 8 | Int(b[at + 2]) << 16 | Int(b[at + 3]) << 24
            at += 4
            return v
        }
        guard let vendor = u32(), at + vendor <= b.count else { return }
        at += vendor
        guard let count = u32() else { return }
        for _ in 0..<min(count, 1000) {
            guard let length = u32(), length >= 0, at + length <= b.count else { return }
            apply(comment: String(decoding: b[at..<at + length], as: UTF8.self))
            at += length
        }
    }

    static func pictureData(fromFlacBlock b: [UInt8]) -> Data? {
        var at = 4
        func u32() -> Int? {
            guard at + 4 <= b.count else { return nil }
            let v = Int(b[at]) << 24 | Int(b[at + 1]) << 16 | Int(b[at + 2]) << 8 | Int(b[at + 3])
            at += 4
            return v
        }
        guard let mime = u32() else { return nil }
        at += mime
        guard let desc = u32() else { return nil }
        at += desc + 16
        guard let length = u32(), length > 0, at + length <= b.count else { return nil }
        return Data(b[at..<at + length])
    }

    public static func readFLAC(at url: URL) -> EmbeddedTags? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard (try? handle.read(upToCount: 4)) == Data("fLaC".utf8) else { return nil }
        var tags = EmbeddedTags()
        while let header = try? handle.read(upToCount: 4), header.count == 4 {
            let h = [UInt8](header)
            let last = h[0] & 0x80 != 0
            let type = h[0] & 0x7F
            let length = Int(h[1]) << 16 | Int(h[2]) << 8 | Int(h[3])
            if type == 0 || type == 4 || type == 6 {
                guard let body = try? handle.read(upToCount: length), body.count == length else { break }
                let b = [UInt8](body)
                if type == 0 && b.count >= 18 {
                    let rate = Int(b[10]) << 12 | Int(b[11]) << 4 | Int(b[12]) >> 4
                    tags.sampleRate = Double(rate)
                    tags.channels = Int((b[12] >> 1) & 0x07) + 1
                    tags.bitDepth = (Int(b[12] & 1) << 4 | Int(b[13]) >> 4) + 1
                    let samples = UInt64(b[13] & 0x0F) << 32 | UInt64(b[14]) << 24 | UInt64(b[15]) << 16 | UInt64(b[16]) << 8 | UInt64(b[17])
                    if rate > 0 && samples > 0 { tags.duration = Double(samples) / Double(rate) }
                } else if type == 4 {
                    tags.applyVorbisComments(b)
                } else if type == 6 {
                    tags.picture = pictureData(fromFlacBlock: b) ?? tags.picture
                }
            } else {
                guard let offset = try? handle.offset(), (try? handle.seek(toOffset: offset + UInt64(length))) != nil else { break }
            }
            if last { break }
        }
        return tags
    }

    public static func readOgg(at url: URL) -> EmbeddedTags? {
        guard var reader = try? OggPacketReader(url: url) else { return nil }
        guard let first = try? reader.nextPacket(), let second = try? reader.nextPacket() else { return nil }
        var tags = EmbeddedTags()
        let head = [UInt8](first)
        if head.starts(with: Array("OpusHead".utf8)) && head.count >= 19 {
            tags.channels = Int(head[9])
            tags.sampleRate = 48000
            if second.starts(with: Array("OpusTags".utf8)) { tags.applyVorbisComments([UInt8](second.dropFirst(8))) }
        } else if head.count >= 16 && head[0] == 1 {
            tags.channels = Int(head[11])
            tags.sampleRate = Double(Int(head[12]) | Int(head[13]) << 8 | Int(head[14]) << 16 | Int(head[15]) << 24)
            if second.count > 7 { tags.applyVorbisComments([UInt8](second.dropFirst(7))) }
        } else {
            return nil
        }
        return tags
    }
}
