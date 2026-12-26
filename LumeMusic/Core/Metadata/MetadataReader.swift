import AVFoundation
import LumeCore

struct AudioMetadata: Sendable {
    var title = ""
    var artist = ""
    var album = ""
    var genre = ""
    var year = 0
    var trackNumber = 0
    var duration = 0.0
    var bitrate = 0
    var sampleRate = 0.0
    var bitDepth = 0
    var channels = 0
    var lyrics: String?
    var replayGainDB: Double?
    var replayPeak: Double?
    var artwork: Data?
}

enum MetadataError: Error { case unreadable }

enum MetadataReader {
    /// Reads tags and verifies that the audio can really be opened.
    static func read(url: URL, format: AudioFormat, fileSize: Int) async throws -> AudioMetadata {
        var m = AudioMetadata()
        switch format {
        case .oggVorbis:
            let decoder = try VorbisDecoder(url: url)
            guard decoder.frameCount > 0, decoder.sampleRate > 0 else { throw MetadataError.unreadable }
            m.duration = Double(decoder.frameCount) / Double(decoder.sampleRate)
        case .oggOpus:
            let temp = Storage.staging.appendingPathComponent(UUID().uuidString + ".caf")
            defer { try? FileManager.default.removeItem(at: temp) }
            let frames = try OpusRemuxer.remux(source: url, destination: temp)
            m.duration = Double(frames) / 48000
            _ = try AVAudioFile(forReading: temp)
        default:
            let file = try AVAudioFile(forReading: url)
            let format = file.fileFormat
            guard file.length > 0, format.sampleRate > 0 else { throw MetadataError.unreadable }
            m.duration = Double(file.length) / file.processingFormat.sampleRate
            m.sampleRate = format.sampleRate
            m.channels = Int(format.channelCount)
            let description = format.streamDescription.pointee
            m.bitDepth = Int(description.mBitsPerChannel)
            if description.mFormatID == kAudioFormatAppleLossless {
                m.bitDepth = [1: 16, 2: 20, 3: 24, 4: 32][Int(description.mFormatFlags)] ?? 16
            }
        }

        if format == .flac || format == .oggVorbis || format == .oggOpus {
            let tags = format == .flac ? EmbeddedTags.readFLAC(at: url) : EmbeddedTags.readOgg(at: url)
            if let t = tags {
                m.title = t.title ?? ""
                m.artist = t.artist ?? ""
                m.album = t.album ?? ""
                m.genre = t.genre ?? ""
                m.year = t.year ?? 0
                m.trackNumber = t.trackNumber ?? 0
                m.lyrics = t.lyrics
                m.replayGainDB = t.replayGainDB
                m.replayPeak = t.replayPeak
                m.artwork = t.picture
                m.sampleRate = t.sampleRate ?? m.sampleRate
                m.channels = t.channels ?? m.channels
                m.bitDepth = t.bitDepth ?? m.bitDepth
            }
        } else {
            await readAssetTags(url: url, into: &m)
        }
        if m.duration > 0 { m.bitrate = Int(Double(fileSize * 8) / m.duration) }
        return m
    }

    private static func readAssetTags(url: URL, into m: inout AudioMetadata) async {
        let asset = AVURLAsset(url: url)
        var items = (try? await asset.load(.metadata)) ?? []
        items += (try? await asset.load(.commonMetadata)) ?? []
        for item in items {
            let key = (item.identifier?.rawValue ?? "").lowercased()
            if item.commonKey == .commonKeyArtwork {
                if m.artwork == nil { m.artwork = try? await item.load(.dataValue) }
                continue
            }
            let text = (try? await item.load(.stringValue)) ?? nil
            if let text, !text.isEmpty {
                switch item.commonKey {
                case .commonKeyTitle?: m.title = text
                case .commonKeyArtist?: m.artist = text
                case .commonKeyAlbumName?: m.album = text
                case .commonKeyType?: if m.genre.isEmpty { m.genre = text }
                case .commonKeyCreationDate?: if m.year == 0 { m.year = Int(text.prefix(4)) ?? 0 }
                default: break
                }
                // ID3 and iTunes specific frames.
                if key.hasSuffix("/tcon") || key.hasSuffix("%a9gen") { m.genre = text }
                if key.hasSuffix("/tdrc") || key.hasSuffix("/tyer") || key.hasSuffix("%a9day") { m.year = Int(text.prefix(4)) ?? m.year }
                if key.hasSuffix("/trck") { m.trackNumber = Int(text.split(separator: "/").first ?? "") ?? 0 }
                if key.hasSuffix("/uslt") || key.hasSuffix("%a9lyr") { m.lyrics = text }
                if key.hasSuffix("/txxx") {
                    let info = (try? await item.load(.extraAttributes))?[.info] as? String ?? ""
                    if info.uppercased() == "REPLAYGAIN_TRACK_GAIN" { m.replayGainDB = ReplayGain.parse(text) }
                    if info.uppercased() == "REPLAYGAIN_TRACK_PEAK" { m.replayPeak = Double(text) }
                }
            } else if key.hasSuffix("/trkn"), let data = try? await item.load(.dataValue), data.count >= 4 {
                m.trackNumber = Int(data[data.startIndex + 2]) << 8 | Int(data[data.startIndex + 3])
            }
        }
        if m.lyrics == nil { m.lyrics = (try? await asset.load(.lyrics)) ?? nil }
    }
}
