import AVFoundation
import LumeCore
import XCTest
import ZIPFoundation
@testable import LumeMusic

private final class Marker {}

private func fixture(_ name: String) throws -> URL {
    try XCTUnwrap(Bundle(for: Marker.self).resourceURL?.appendingPathComponent("Fixtures/\(name)"))
}

/// Fresh copies: the importer may delete files that sit in a temporary directory.
private func workCopy(_ names: [String]) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("work-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for name in names { try FileManager.default.copyItem(at: fixture(name), to: folder.appendingPathComponent(name)) }
    return folder
}

private let allFormats = ["tone.mp3", "tone.flac", "tone.wav", "tone.aac", "tone.m4a", "tone-alac.m4a", "tone.aif", "tone.ogg", "tone.opus"]

final class FormatPlaybackTests: XCTestCase {
    func testEveryFormatDecodesToAudibleSamples() async throws {
        for name in allFormats {
            let source = try fixture(name)
            let format = try XCTUnwrap(AudioFormat.sniff(fileAt: source), name)
            let url = try await AudioConverter.shared.playableURL(source: source, format: format, id: UUID())
            let file = try AVAudioFile(forReading: url)
            let seconds = Double(file.length) / file.processingFormat.sampleRate
            XCTAssertEqual(seconds, 2, accuracy: 0.15, name)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
            try file.read(into: buffer)
            let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
            XCTAssertGreaterThan(samples.map(abs).max() ?? 0, 0.05, name)
        }
    }

    @MainActor
    func testEqualizerChangesTheSignal() throws {
        func level(boost: Float) throws -> Float {
            let engine = PlaybackEngine(offline: true)
            var gains = [Float](repeating: 0, count: 10)
            gains[4] = boost  // 500 Hz, next to the 440 Hz test tone
            engine.setEqualizer(enabled: true, gains: gains, preamp: 0)
            try engine.load(EngineItem(id: UUID(), url: try fixture("tone.wav"), gain: 1), autoplay: true)
            _ = try engine.renderRMS(frames: 8192)
            return try engine.renderRMS(frames: 24000)
        }
        let flat = try level(boost: 0)
        XCTAssertGreaterThan(flat, 0.01)
        XCTAssertGreaterThan(try level(boost: 12), flat * 1.8)
        XCTAssertLessThan(try level(boost: -12), flat * 0.7)
    }
}

@MainActor
final class ImportTests: XCTestCase {
    private func importAll(_ urls: [URL], into library: LibraryStore) async -> Importer {
        let importer = Importer(library: library)
        importer.start(urls)
        await importer.wait()
        return importer
    }

    func testBulkImportDuplicatesDamagedAndLyrics() async throws {
        let library = LibraryStore(inMemory: true)
        let folder = try workCopy(allFormats + ["broken.mp3"])
        try "[00:00.50]line".write(to: folder.appendingPathComponent("tone.lrc"), atomically: true, encoding: .utf8)
        let first = await importAll([folder], into: library)
        XCTAssertEqual(first.added, allFormats.count)
        XCTAssertEqual(first.failures.count, 1)
        XCTAssertEqual(library.tracks.count, allFormats.count)
        XCTAssertTrue(library.tracks.contains { $0.lyrics == "[00:00.50]line" })
        let flac = try XCTUnwrap(library.tracks.first { $0.format == "flac" })
        XCTAssertEqual(flac.title, "Тон")
        XCTAssertEqual(flac.replayGainDB, -3.5)
        XCTAssertTrue(library.tracks.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })

        let again = await importAll([try workCopy(["tone.mp3"])], into: library)
        XCTAssertEqual(again.added, 0)
        XCTAssertEqual(again.failures.first?.reason, .duplicate)
        library.delete(library.tracks.map(\.id))
        XCTAssertTrue(library.tracks.isEmpty)
    }

    func testZipImport() async throws {
        let folder = try workCopy(["tone.mp3", "tone.flac"])
        let zip = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).zip")
        try FileManager.default.zipItem(at: folder, to: zip)
        let library = LibraryStore(inMemory: true)
        let importer = await importAll([zip], into: library)
        XCTAssertEqual(importer.added, 2)
        library.delete(library.tracks.map(\.id))
    }

    func testPlaylistsBackupAndM3U() async throws {
        let library = LibraryStore(inMemory: true)
        _ = await importAll([try workCopy(["tone.mp3", "tone.wav"])], into: library)
        let playlist = library.createPlaylist(name: "Mix", trackIDs: library.tracks.map(\.id))
        let m3u = try String(contentsOf: XCTUnwrap(library.exportM3U(playlist)), encoding: .utf8)
        XCTAssertEqual(library.importM3U(text: m3u, name: "Copy"), 2)
        library.tracks[0].isFavorite = true
        let backup = try Data(contentsOf: XCTUnwrap(library.makeBackup()))
        library.tracks[0].isFavorite = false
        library.delete(playlist)
        XCTAssertEqual(library.restore(from: backup), 2)
        XCTAssertEqual(library.favorites.count, 1)
        XCTAssertTrue(library.playlists.contains { $0.name == "Mix" })
        library.delete(library.tracks.map(\.id))
        XCTAssertTrue(library.playlists.allSatisfy { $0.trackIDs.isEmpty })
    }

    func testWiFiTransferEndToEnd() async throws {
        let library = LibraryStore(inMemory: true)
        let importer = Importer(library: library)
        let server = TransferServer(importer: importer)
        server.start(port: 0)
        defer { server.stop() }
        for _ in 0..<50 where server.address == nil { try await Task.sleep(for: .milliseconds(100)) }
        let port = try XCTUnwrap(server.address.flatMap { URL(string: $0)?.port }, server.errorMessage ?? "no address")
        let base = "http://127.0.0.1:\(port)"

        func send(_ path: String, method: String = "POST", token: String? = nil, body: Data? = nil) async throws -> (Int, Data) {
            var request = URLRequest(url: try XCTUnwrap(URL(string: base + path)))
            request.httpMethod = method
            if let token { request.setValue(token, forHTTPHeaderField: "X-Lume-Token") }
            let data: Data
            let response: URLResponse
            if let body {
                (data, response) = try await URLSession.shared.upload(for: request, from: body)
            } else {
                (data, response) = try await URLSession.shared.data(for: request)
            }
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        }

        let page = try await send("/", method: "GET")
        XCTAssertEqual(page.0, 200)
        XCTAssertTrue(String(decoding: page.1, as: UTF8.self).contains("LUME"))
        let audio = try Data(contentsOf: fixture("tone.mp3"))
        let rejected = try await send("/upload?name=a.mp3", body: audio)
        XCTAssertEqual(rejected.0, 401)
        let auth = try await send("/auth?code=\(server.code)")
        XCTAssertEqual(auth.0, 200)
        let token = try XCTUnwrap((try JSONSerialization.jsonObject(with: auth.1) as? [String: String])?["token"])
        let fake = try await send("/upload?name=fake.mp3", token: token, body: Data("hello world, not audio".utf8))
        XCTAssertEqual(fake.0, 415)
        let uploaded = try await send("/upload?name=..%2F..%2Fsong.mp3&folder=Road", token: token, body: audio)
        XCTAssertEqual(uploaded.0, 200)
        await importer.wait()
        XCTAssertEqual(library.tracks.count, 1)
        XCTAssertEqual(library.tracks.first?.originalName, "song.mp3")
        XCTAssertEqual(library.tracks.first?.folder, "Road")
        library.delete(library.tracks.map(\.id))
    }
}

@MainActor
final class PlayerTests: XCTestCase {
    func testPlaysAdvancesAndRestores() async throws {
        let library = LibraryStore(inMemory: true)
        let importer = Importer(library: library)
        importer.start([try workCopy(["tone.wav", "tone.aif"])])
        await importer.wait()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "player-tests"))
        defaults.removePersistentDomain(forName: "player-tests")
        let settings = AppSettings(defaults: defaults)
        let player = PlayerController(library: library, settings: settings, defaults: defaults, silent: true)
        let tracks = library.tracks
        player.play(tracks)
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(player.isPlaying)
        XCTAssertGreaterThan(player.position, 0.2)
        try await Task.sleep(for: .seconds(2))
        XCTAssertEqual(player.current?.id, tracks[1].id, "did not move to the next track")
        player.pause()
        player.seek(to: 1)
        let restored = PlayerController(library: library, settings: settings, defaults: defaults, silent: true)
        XCTAssertEqual(restored.current?.id, tracks[1].id)
        XCTAssertEqual(restored.position, 1, accuracy: 0.01)
        XCTAssertFalse(restored.isPlaying)
        library.delete(library.tracks.map(\.id))
    }

    /// Two tracks long enough for the second to be queued while the first still plays.
    func testGaplessTransitionKeepsTime() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let files = try [("gapless-a", 300.0), ("gapless-b", 500.0)].map { name, frequency -> URL in
            let url = folder.appendingPathComponent(name + ".caf")
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8 * 44100))
            buffer.frameLength = buffer.frameCapacity
            for i in 0..<Int(buffer.frameLength) {
                buffer.floatChannelData![0][i] = Float(sin(2 * Double.pi * frequency * Double(i) / 44100) * 0.2)
            }
            try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
            return url
        }
        let library = LibraryStore(inMemory: true)
        let importer = Importer(library: library)
        importer.start(files)
        await importer.wait()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "gapless-tests"))
        defaults.removePersistentDomain(forName: "gapless-tests")
        let player = PlayerController(library: library, settings: AppSettings(defaults: defaults), defaults: defaults, silent: true)
        let tracks = library.tracks.sorted { $0.title < $1.title }
        XCTAssertEqual(tracks.count, 2)
        player.play(tracks)
        var trace: [String] = []
        for _ in 0..<22 {
            try await Task.sleep(for: .milliseconds(500))
            trace.append("\(player.current?.title ?? "-") \(String(format: "%.1f", player.position))")
        }
        let story = trace.joined(separator: " | ")
        XCTAssertEqual(player.current?.id, tracks.last?.id, story)
        XCTAssertTrue((1.0...5.0).contains(player.position), story)
        player.pause()
        library.delete(tracks.map(\.id))
    }

    func testEveryTranslationResolves() throws {
        for language in ["en", "ru", "ro"] {
            let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"), language)
            let bundle = try XCTUnwrap(Bundle(path: path))
            XCTAssertNotEqual(bundle.localizedString(forKey: "Playlists", value: "?", table: nil), "?", language)
        }
    }
}
