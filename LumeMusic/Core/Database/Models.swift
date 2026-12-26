import Foundation
import LumeCore
import SwiftData

@Model
final class Track {
    @Attribute(.unique) var id: UUID
    var title: String
    var artist: String
    var album: String
    var genre: String
    var year: Int
    var trackNumber: Int
    var duration: Double
    /// File name inside the Music directory.
    var fileName: String
    var originalName: String
    var folder: String
    var format: String
    var bitrate: Int
    var sampleRate: Double
    var bitDepth: Int
    var channels: Int
    var fileSize: Int
    var contentHash: String
    var artworkID: String?
    var dateAdded: Date
    var isFavorite: Bool = false
    var playCount: Int = 0
    var skipCount: Int = 0
    var lastPlayed: Date?
    var lyrics: String?
    var replayGainDB: Double?
    var replayPeak: Double?

    init(id: UUID, title: String, artist: String, album: String, genre: String, year: Int, trackNumber: Int,
         duration: Double, fileName: String, originalName: String, folder: String, format: String, bitrate: Int,
         sampleRate: Double, bitDepth: Int, channels: Int, fileSize: Int, contentHash: String, artworkID: String?,
         dateAdded: Date = .now) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.genre = genre
        self.year = year
        self.trackNumber = trackNumber
        self.duration = duration
        self.fileName = fileName
        self.originalName = originalName
        self.folder = folder
        self.format = format
        self.bitrate = bitrate
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.channels = channels
        self.fileSize = fileSize
        self.contentHash = contentHash
        self.artworkID = artworkID
        self.dateAdded = dateAdded
    }

    var audioFormat: AudioFormat { AudioFormat(rawValue: format) ?? .mp3 }
    var displayArtist: String { artist.isEmpty ? L("Unknown Artist") : artist }
    var displayAlbum: String { album.isEmpty ? L("Unknown Album") : album }
    var url: URL { Storage.music.appendingPathComponent(fileName) }

    var facts: TrackFacts {
        TrackFacts(id: id, title: title, artist: artist, album: album, genre: genre, duration: duration,
                   dateAdded: dateAdded, isFavorite: isFavorite, playCount: playCount, skipCount: skipCount, lastPlayed: lastPlayed)
    }

    /// "FLAC · 44.1 kHz · 16 bit · 912 kbps"
    var qualityDescription: String {
        var parts = [audioFormat.displayName]
        if format == "m4a" && bitDepth > 0 { parts[0] = "ALAC" }
        if sampleRate > 0 { parts.append(String(format: "%g kHz", sampleRate / 1000)) }
        if bitDepth > 0 { parts.append("\(bitDepth) bit") }
        if bitrate > 0 { parts.append("\(bitrate / 1000) kbps") }
        return parts.joined(separator: " · ")
    }
}

@Model
final class Playlist {
    @Attribute(.unique) var id: UUID
    var name: String
    var details: String
    /// Optional playlist folder; empty means top level.
    var folder: String
    var isPinned: Bool
    var artworkID: String?
    var trackIDs: [UUID]
    var dateCreated: Date

    init(name: String, details: String = "", folder: String = "", trackIDs: [UUID] = []) {
        id = UUID()
        self.name = name
        self.details = details
        self.folder = folder
        isPinned = false
        self.trackIDs = trackIDs
        dateCreated = .now
    }
}

@Model
final class PlayEvent {
    var trackID: UUID
    var date: Date
    var seconds: Double
    var counted: Bool

    init(trackID: UUID, date: Date, seconds: Double, counted: Bool) {
        self.trackID = trackID
        self.date = date
        self.seconds = seconds
        self.counted = counted
    }

    var record: PlayRecord { PlayRecord(trackID: trackID, date: date, seconds: seconds, counted: counted) }
}
