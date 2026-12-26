#if DEBUG
import AVFoundation
import UIKit
import LumeCore

/// Debug builds only: fills an in-memory library with synthesised test tones for UI tests and screenshots.
@MainActor
enum DemoLibrary {
    static func seed(into environment: AppEnvironment) {
        let songs: [(String, String, String, String, Double)] = [
            ("Aurora Drift", "Neon Harbor", "Glass Horizons", "Electronic", 0.76),
            ("Midnight Tram", "Neon Harbor", "Glass Horizons", "Electronic", 0.76),
            ("Paper Lanterns", "Mira Vale", "Soft Weather", "Chill", 0.52),
            ("Северный свет", "Полюс", "Тишина", "Ambient", 0.58),
            ("Dor de vară", "Lina Sora", "Câmpuri", "Folk", 0.08),
            ("Violet Motorway", "Kito", "Night Shift", "Phonk", 0.94),
        ]
        var tracks: [Track] = []
        for (index, song) in songs.enumerated() {
            let id = UUID()
            let fileName = "demo-\(index).caf"
            let url = Storage.music.appendingPathComponent(fileName)
            writeTone(to: url, frequency: 220 * pow(2, Double(index) / 6), seconds: 24)
            let track = Track(id: id, title: song.0, artist: song.1, album: song.2, genre: song.3, year: 2026, trackNumber: index + 1,
                              duration: 24, fileName: fileName, originalName: "\(song.1) - \(song.0).caf", folder: "Demo", format: "caf",
                              bitrate: 705_000, sampleRate: 44100, bitDepth: 16, channels: 1, fileSize: 2_100_000,
                              contentHash: "demo-\(index)", artworkID: cover(hue: song.4, variant: index / 2),
                              dateAdded: .now.addingTimeInterval(Double(-index) * 3600))
            track.isFavorite = index % 2 == 0
            track.playCount = 12 - index
            track.lastPlayed = .now.addingTimeInterval(Double(-index) * 5000)
            track.lyrics = "[00:00.00]Soft lights over the harbor\n[00:04.00]Glass and violet rain\n[00:08.00]Every street is humming\n[00:12.00]Calling out your name\n[00:16.00]Hold the night a little\n[00:20.00]Till it glows again"
            tracks.append(track)
        }
        environment.library.insert(tracks)
        environment.library.createPlaylist(name: "Night Drive", trackIDs: tracks.prefix(4).map(\.id))
        for (day, track) in tracks.enumerated() {
            environment.library.record(trackID: track.id, seconds: 24, completed: true, collect: true)
            environment.library.events.last?.date = .now.addingTimeInterval(Double(-day) * 86400)
        }
        environment.library.commit()
        environment.settings.collectStatistics = true
    }

    private static func writeTone(to url: URL, frequency: Double, seconds: Double) {
        try? FileManager.default.removeItem(at: url)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(44100 * seconds)),
              let file = try? AVAudioFile(forWriting: url, settings: format.settings) else { return }
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<Int(buffer.frameLength) {
            let t = Double(i) / 44100
            let pulse = 0.5 + 0.5 * sin(2 * .pi * 2 * t)
            let sample = sin(2 * .pi * frequency * t) + 0.5 * sin(2 * .pi * frequency * 3 * t) * pulse + 0.3 * sin(2 * .pi * frequency * 8.1 * t)
            buffer.floatChannelData![0][i] = Float(sample * 0.1)
        }
        try? file.write(from: buffer)
    }

    /// Original abstract covers.
    private static func cover(hue: Double, variant: Int) -> String? {
        let size = CGSize(width: 800, height: 800)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(hue: hue, saturation: 0.75, brightness: 0.28, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for i in 0..<5 {
                UIColor(hue: (hue + Double(i) * 0.045).truncatingRemainder(dividingBy: 1), saturation: 0.65, brightness: 0.95, alpha: 0.4).setFill()
                let r = 420.0 - Double(i) * 62
                let x = variant == 1 ? 560.0 - Double(i) * 30 : 240.0 + Double(i) * 55
                let y = variant == 2 ? 400.0 : 560.0 - Double(i) * 70
                UIBezierPath(ovalIn: CGRect(x: x - r / 2, y: y - r / 2, width: r, height: r)).fill()
            }
        }
        return image.pngData().flatMap(ArtworkStore.save)
    }
}
#endif
