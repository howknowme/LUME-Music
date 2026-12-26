#if DEBUG
import AVFoundation
import UIKit
import LumeCore

/// Debug builds only: fills an in-memory library with synthesised test tones for UI tests and screenshots.
@MainActor
enum DemoLibrary {
    static func seed(into environment: AppEnvironment) {
        let songs: [(String, String, String, String)] = [
            ("Aurora Drift", "Neon Harbor", "Glass Horizons", "Electronic"),
            ("Midnight Tram", "Neon Harbor", "Glass Horizons", "Electronic"),
            ("Paper Lanterns", "Mira Vale", "Soft Weather", "Chill"),
            ("Северный свет", "Полюс", "Тишина", "Ambient"),
            ("Dor de vară", "Lina Sora", "Câmpuri", "Folk"),
            ("Violet Motorway", "Kito", "Night Shift", "Phonk"),
        ]
        let albumIndex = [0, 0, 1, 2, 3, 4]
        var tracks: [Track] = []
        for (index, song) in songs.enumerated() {
            let id = UUID()
            let fileName = "demo-\(index).caf"
            let url = Storage.music.appendingPathComponent(fileName)
            writeTone(to: url, frequency: 220 * pow(2, Double(index) / 6), seconds: 24)
            let track = Track(id: id, title: song.0, artist: song.1, album: song.2, genre: song.3, year: 2026, trackNumber: index + 1,
                              duration: 24, fileName: fileName, originalName: "\(song.1) - \(song.0).caf", folder: "Demo", format: "caf",
                              bitrate: 705_000, sampleRate: 44100, bitDepth: 16, channels: 1, fileSize: 2_100_000,
                              contentHash: "demo-\(index)", artworkID: cover(album: albumIndex[index], title: song.2),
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
            // Quiet intro, loud chorus, fade: so that the waveform looks like a song.
            let sections: [Double] = [0.25, 0.55, 1, 0.45, 0.9, 0.35]
            let wobble: Double = abs(sin(t * (2.3 + frequency / 400)) * cos(t * 0.9))
            let envelope: Double = sections[min(Int(t / 4), 5)] * (0.5 + 0.5 * wobble)
            buffer.floatChannelData![0][i] = Float(sample * 0.14 * envelope)
        }
        try? file.write(from: buffer)
    }

    /// Five original covers, one per album.
    private static func cover(album: Int, title: String) -> String? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 800), format: format).image { context in
            func fill(_ hex: UInt32, _ path: UIBezierPath) {
                UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1).setFill()
                path.fill()
            }
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> UIBezierPath { UIBezierPath(rect: CGRect(x: x, y: y, width: w, height: h)) }
            func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> UIBezierPath { UIBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
            func polygon(_ points: [(CGFloat, CGFloat)]) -> UIBezierPath {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: points[0].0, y: points[0].1))
                for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
                path.close()
                return path
            }
            func write(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: UIColor) {
                (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                    .font: UIFont.systemFont(ofSize: size, weight: .bold, width: .expanded), .foregroundColor: color,
                ])
            }
            switch album {
            case 0: // A sun cut by the horizon.
                fill(0x12355B, rect(0, 0, 800, 800))
                fill(0xF4D35E, circle(400, 390, 230))
                for i in 0..<6 { fill(0x12355B, rect(0, 400 + CGFloat(i) * 44, 800, 8 + CGFloat(i) * 6)) }
                write(title, 56, 700, 44, .white)
            case 1: // Arches.
                fill(0xA9BCA0, rect(0, 0, 800, 800))
                fill(0x2F4B3F, UIBezierPath(roundedRect: CGRect(x: 120, y: 210, width: 360, height: 700), cornerRadius: 180))
                fill(0xEFE9DC, circle(560, 300, 130))
                write(title, 56, 60, 48, UIColor(white: 0.1, alpha: 1))
            case 2: // Almost nothing.
                fill(0xE8E6E1, rect(0, 0, 800, 800))
                fill(0x141414, circle(400, 330, 64))
                fill(0x141414, rect(80, 560, 640, 3))
                write(title, 80, 590, 56, UIColor(white: 0.08, alpha: 1))
            case 3: // Fields to the horizon.
                fill(0x8FBBD9, rect(0, 0, 800, 800))
                let colours: [UInt32] = [0x3F6B35, 0xD9A521, 0x7A8F2A, 0xE8C547, 0x2F5233]
                for (i, colour) in colours.enumerated() {
                    let left = CGFloat(i) * 360 - 500
                    fill(colour, polygon([(400, 380), (left + 360, 800), (left, 800)]))
                }
                fill(0x3F6B35, polygon([(0, 380), (400, 380), (0, 620)]))
                fill(0x2F5233, polygon([(800, 380), (400, 380), (800, 620)]))
                write(title, 56, 56, 56, UIColor(white: 0.08, alpha: 1))
            default: // A red band through the night.
                fill(0x0B0B0C, rect(0, 0, 800, 800))
                fill(0xFF4D23, polygon([(0, 560), (800, 180), (800, 360), (0, 740)]))
                let words = title.uppercased().split(separator: " ")
                for (i, word) in words.enumerated() { write(String(word), 56, 52 + CGFloat(i) * 92, 84, .white) }
            }
        }
        return image.pngData().flatMap(ArtworkStore.save)
    }
}
#endif
