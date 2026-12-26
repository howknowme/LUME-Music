import XCTest
@testable import LumeCore

private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")

final class FormatTests: XCTestCase {
    func testSniffsEveryFixtureByContent() {
        let expected: [String: AudioFormat] = [
            "tone.opus": .oggOpus, "tone.ogg": .oggVorbis, "tone.flac": .flac, "tone.mp3": .mp3, "tone.m4a": .m4a,
            "tone-alac.m4a": .m4a, "tone.aac": .aac, "tone.wav": .wav, "tone.aif": .aiff,
        ]
        for (name, format) in expected {
            XCTAssertEqual(AudioFormat.sniff(fileAt: fixtures.appendingPathComponent(name)), format, name)
        }
        XCTAssertNil(AudioFormat.sniff(fileAt: fixtures.appendingPathComponent("broken.mp3")))
    }

    func testPathSafety() {
        XCTAssertEqual(PathSafety.safeFileName("../../etc/passwd"), "passwd")
        XCTAssertEqual(PathSafety.safeFileName("C:\\Music\\a.mp3"), "a.mp3")
        XCTAssertEqual(PathSafety.safeFileName("...hidden.mp3"), "hidden.mp3")
        XCTAssertNil(PathSafety.safeFileName(".."))
        XCTAssertNil(PathSafety.safeRelativePath("a/../../b"))
        XCTAssertNil(PathSafety.safeRelativePath("/abs"))
        XCTAssertEqual(PathSafety.safeRelativePath("Artist/Song.mp3"), "Artist/Song.mp3")
        XCTAssertLessThanOrEqual(PathSafety.safeFileName(String(repeating: "ё", count: 300) + ".mp3")!.utf8.count, 200)
        XCTAssertEqual(PathSafety.uniqueName("a.mp3") { ["a.mp3", "a 2.mp3"].contains($0) }, "a 3.mp3")
    }

    func testFlacAndOggTags() throws {
        let flac = try XCTUnwrap(EmbeddedTags.readFLAC(at: fixtures.appendingPathComponent("tone.flac")))
        XCTAssertEqual(flac.title, "Тон")
        XCTAssertEqual(flac.sampleRate, 22050)
        XCTAssertEqual(flac.channels, 1)
        XCTAssertEqual(flac.trackNumber, 3)
        XCTAssertEqual(flac.replayGainDB, -3.5)
        XCTAssertEqual(try XCTUnwrap(flac.duration), 2, accuracy: 0.01)
        for name in ["tone.ogg", "tone.opus"] {
            let tags = try XCTUnwrap(EmbeddedTags.readOgg(at: fixtures.appendingPathComponent(name)), name)
            XCTAssertEqual(tags.title, "Тон", name)
            XCTAssertEqual(tags.artist, "LUME", name)
            XCTAssertEqual(tags.year, 2026, name)
        }
    }

    func testOpusRemuxProducesCAF() throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("lume-test.caf")
        let frames = try OpusRemuxer.remux(source: fixtures.appendingPathComponent("tone.opus"), destination: out)
        XCTAssertEqual(Double(frames) / 48000, 2, accuracy: 0.03)
        XCTAssertEqual(AudioFormat.sniff(fileAt: out), .caf)
        XCTAssertThrowsError(try OpusRemuxer.remux(source: fixtures.appendingPathComponent("tone.ogg"), destination: out))
    }

    func testVorbisDecodes() throws {
        let decoder = try VorbisDecoder(url: fixtures.appendingPathComponent("tone.ogg"))
        XCTAssertEqual(decoder.sampleRate, 48000)
        XCTAssertEqual(decoder.channels, 2)
        var buffer = [Float](repeating: 0, count: 4096 * 2)
        var total = 0
        var peak: Float = 0
        while true {
            let n = buffer.withUnsafeMutableBufferPointer { decoder.read(into: $0.baseAddress!, maxFrames: 4096) }
            if n == 0 { break }
            total += n
            peak = max(peak, buffer[0..<n * 2].map(abs).max() ?? 0)
        }
        XCTAssertEqual(Double(total) / 48000, 2, accuracy: 0.05)
        XCTAssertGreaterThan(peak, 0.05)
    }
}

final class QueueTests: XCTestCase {
    private let ids = (0..<5).map { _ in UUID() }

    func testRepeatModes() {
        var q = PlaybackQueue()
        q.load(ids, startAt: 4)
        XCTAssertNil(q.nextIndex(automatic: true))
        q.repeatMode = .all
        XCTAssertEqual(q.peekNext(), ids[0])
        q.repeatMode = .one
        XCTAssertEqual(q.peekNext(automatic: true), ids[4])
        XCTAssertEqual(q.peekNext(automatic: false), ids[0])
    }

    func testShuffleKeepsCurrentAndRestoresOrder() {
        var q = PlaybackQueue()
        q.load(ids, startAt: 2)
        q.setShuffle(true)
        XCTAssertEqual(q.current, ids[2])
        XCTAssertEqual(Set(q.items), Set(ids))
        q.setShuffle(false)
        XCTAssertEqual(q.items, ids)
        XCTAssertEqual(q.index, 2)
    }

    func testEditing() {
        var q = PlaybackQueue()
        q.load(ids, startAt: 1)
        q.moveUpNext(from: IndexSet(integer: 2), to: 0)
        XCTAssertEqual(q.upNext, [ids[4], ids[2], ids[3]])
        q.removeUpNext(at: 0)
        XCTAssertEqual(q.upNext, [ids[2], ids[3]])
        let extra = UUID()
        q.playNext(extra)
        XCTAssertEqual(q.upNext.first, extra)
        q.purge(ids[0])
        XCTAssertEqual(q.current, ids[1])
    }

    func testCodableRoundTrip() throws {
        var q = PlaybackQueue()
        q.load(ids, startAt: 3, shuffle: true)
        XCTAssertEqual(try JSONDecoder().decode(PlaybackQueue.self, from: JSONEncoder().encode(q)), q)
    }

    func testTransitions() {
        XCTAssertEqual(TransitionPlanner.style(crossfade: 0, gapless: true, sameAudioFormat: true, currentDuration: 100, nextDuration: 100), .gapless)
        XCTAssertEqual(TransitionPlanner.style(crossfade: 30, gapless: true, sameAudioFormat: true, currentDuration: 100, nextDuration: 10), .crossfade(seconds: 5))
        XCTAssertEqual(TransitionPlanner.style(crossfade: 0, gapless: true, sameAudioFormat: false, currentDuration: 100, nextDuration: 100), .sequential)
        let mid = TransitionPlanner.gains(progress: 0.5)
        XCTAssertEqual(mid.out * mid.out + mid.in * mid.in, 1, accuracy: 0.001)
        XCTAssertEqual(ReplayGain.linearGain(gainDB: 12, peak: 0.9), 1 / 0.9, accuracy: 0.001)
        XCTAssertEqual(ReplayGain.parse("-6.54 dB"), -6.54)
    }
}

final class TextTests: XCTestCase {
    private func index(_ titles: [[String]]) -> (SearchIndex, [UUID]) {
        let ids = titles.map { _ in UUID() }
        return (SearchIndex(zip(ids, titles).map { SearchIndex.Document(id: $0, fields: $1) }), ids)
    }

    func testSearchAcrossScriptsAndTypos() {
        let (idx, ids) = index([["Группа крови", "Кино"], ["Dragostea din tei", "O-Zone"], ["Șapte seri", "Țara"], ["Blinding Lights", "The Weeknd"]])
        XCTAssertEqual(idx.search("kino"), [ids[0]])
        XCTAssertEqual(idx.search("кино"), [ids[0]])
        XCTAssertEqual(idx.search("sapte"), [ids[2]])
        XCTAssertEqual(idx.search("blindnig"), [ids[3]])
        XCTAssertEqual(idx.search("weeknd ligh"), [ids[3]])
        XCTAssertEqual(idx.search("drag"), [ids[1]])
        XCTAssertTrue(idx.search("zzzz").isEmpty)
        XCTAssertTrue(idx.search("  ").isEmpty)
    }

    func testSearchSpeedOnTenThousandTracks() {
        let (idx, _) = index((0..<10_000).map { ["Song number \($0)", "Artist \($0 % 200)", "Album \($0 % 700)", "file\($0).mp3"] })
        let started = Date()
        XCTAssertFalse(idx.search("artsit 42").isEmpty)
        let elapsed = Date().timeIntervalSince(started)
        print("10k fuzzy search: \(Int(elapsed * 1000)) ms")
        XCTAssertLessThan(elapsed, 3)
    }

    func testLRC() {
        let lyrics = Lyrics(parsing: "[ar:X]\n[offset:500]\n[00:10.50]b\n[00:01.00][00:20.00]a\n")
        XCTAssertTrue(lyrics.isSynced)
        XCTAssertEqual(lyrics.lines.map(\.text), ["a", "b", "a"])
        XCTAssertEqual(lyrics.lines[0].time, 0.5)
        XCTAssertNil(lyrics.activeIndex(at: 0))
        XCTAssertEqual(lyrics.activeIndex(at: 11), 1)
        let plain = Lyrics(parsing: "[Chorus]\nhello")
        XCTAssertFalse(plain.isSynced)
        XCTAssertEqual(plain.lines.map(\.text), ["[Chorus]", "hello"])
    }

    func testM3U() {
        let entries = [M3UEntry(path: "Music/a b.mp3", title: "A - B", duration: 61)]
        XCTAssertEqual(M3U.parse(M3U.write(entries)), entries)
        XCTAssertEqual(M3U.parse("C:\\x\\y%20z.mp3").first?.fileName, "y z.mp3")
    }
}

final class AnalyticsTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func track(_ artist: String, genre: String = "Rock", plays: Int = 0, skips: Int = 0) -> TrackFacts {
        TrackFacts(id: UUID(), title: "t", artist: artist, album: "al", genre: genre, duration: 200,
                   dateAdded: now.addingTimeInterval(-90 * 86400), playCount: plays, skipCount: skips)
    }

    func testStatsAndStreaks() {
        let a = track("A"), b = track("B")
        let records = [0, 1, 2, 10].map { PlayRecord(trackID: a.id, date: now.addingTimeInterval(Double(-$0) * 86400), seconds: 120, counted: true) }
            + [PlayRecord(trackID: b.id, date: now, seconds: 10, counted: false)]
        let s = ListeningStats.compute(records: records, tracks: [a.id: a, b.id: b], period: .week, now: now, calendar: calendar)
        XCTAssertEqual(s.plays, 3)
        XCTAssertEqual(s.seconds, 370)
        XCTAssertEqual(s.topArtists.first?.name, "A")
        XCTAssertEqual(s.topTracks.map(\.id), [a.id])
        XCTAssertEqual(s.currentStreak, 3)
        XCTAssertEqual(s.longestStreak, 3)
        XCTAssertEqual(s.byWeekday.reduce(0, +), 370)
    }

    func testSmartListsAndMixes() {
        let a = track("A", plays: 10), b = track("B", genre: "Jazz", plays: 1, skips: 5)
        XCTAssertEqual(SmartPlaylist.oftenSkipped.tracks([a, b], records: [], now: now, calendar: calendar), [b.id])
        XCTAssertEqual(SmartPlaylist.forgotten.tracks([a, b], records: [], now: now, calendar: calendar).count, 2)
        XCTAssertEqual(Mood.night.tracks([a, b]), [b.id])
        XCTAssertEqual(Recommendations.dailyMix([a, b], day: 7), Recommendations.dailyMix([a, b], day: 7))
        XCTAssertTrue(ListeningRules.countsAsPlay(listened: 100, duration: 200))
        XCTAssertTrue(ListeningRules.countsAsSkip(listened: 5, duration: 200))
    }
}

final class TransferTests: XCTestCase {
    private func head(_ raw: String) -> HTTPRequestHead? {
        if case .complete(let h, _) = HTTPRequestHead.parse(Data(raw.utf8)) { return h }
        return nil
    }

    func testParser() {
        XCTAssertEqual(HTTPRequestHead.parse(Data("GET / HT".utf8)), .incomplete)
        XCTAssertEqual(HTTPRequestHead.parse(Data("junk\r\n\r\n".utf8)), .invalid)
        XCTAssertEqual(HTTPRequestHead.parse(Data("POST / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\n".utf8)), .invalid)
        let h = head("POST /upload?name=%D0%90%20b.mp3 HTTP/1.1\r\nContent-Length: 10\r\n\r\nxx")
        XCTAssertEqual(h?.query["name"], "А b.mp3")
        XCTAssertEqual(h?.contentLength, 10)
    }

    func testCodeAndUploadRules() {
        var s = TransferSession(now: Date())
        XCTAssertEqual(s.code.count, 6)
        let wrong = s.code == "000000" ? "111111" : "000000"
        XCTAssertEqual(s.authenticate(code: wrong), .wrongCode)
        guard case .token(let token) = s.authenticate(code: s.code) else { return XCTFail("no token") }
        XCTAssertEqual(s.authenticate(code: s.code), .alreadyUsed)
        func upload(_ name: String, length: Int = 10, token: String) -> HTTPRequestHead {
            head("POST /upload?name=\(name) HTTP/1.1\r\nContent-Length: \(length)\r\nX-Lume-Token: \(token)\r\n\r\n")!
        }
        let free: Int64 = 1_000_000_000
        XCTAssertEqual(s.admit(upload("..%2F..%2Fa.mp3", token: token), freeBytes: free), .accept(fileName: "a.mp3"))
        XCTAssertEqual(s.admit(upload("a.exe", token: token), freeBytes: free), .reject(status: 415, reason: "unsupported"))
        XCTAssertEqual(s.admit(upload("a.mp3", token: "nope"), freeBytes: free), .reject(status: 401, reason: "unauthorized"))
        XCTAssertEqual(s.admit(upload("a.mp3", token: token), freeBytes: 100), .reject(status: 507, reason: "no_space"))
        XCTAssertEqual(s.admit(upload("a.mp3", token: token), freeBytes: free, now: Date().addingTimeInterval(3600)),
                       .reject(status: 401, reason: "unauthorized"))
    }

    func testLockout() {
        var s = TransferSession()
        let wrong = s.code == "000000" ? "111111" : "000000"
        for _ in 0..<5 { _ = s.authenticate(code: wrong) }
        XCTAssertEqual(s.authenticate(code: s.code), .locked)
    }
}
