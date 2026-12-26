import XCTest
@testable import LumeCore

final class LinkTests: XCTestCase {
    private func web(_ text: String) -> String? {
        if case .web(let url) = LinkSource.classify(text) { return url.absoluteString }
        return nil
    }

    func testClosedServicesAreNamed() {
        let links = [("https://www.youtube.com/watch?v=x", "YouTube"), ("youtu.be/x", "YouTube"),
                     ("https://open.spotify.com/track/1", "Spotify"), ("https://music.apple.com/ru/album/1", "Apple Music"),
                     ("https://music.yandex.ru/album/1", "Яндекс Музыка"), ("m.vk.com/audio1", "VK"), ("https://soundcloud.com/a/b", "SoundCloud")]
        for (link, service) in links { XCTAssertEqual(LinkSource.classify(link), .closed(service: service), link) }
        // A look-alike domain is an ordinary site.
        XCTAssertNotNil(web("https://notyoutube.com/a.mp3"))
    }

    func testRewritesToDirectLinks() {
        XCTAssertEqual(web("http://example.com/a.mp3"), "https://example.com/a.mp3")
        XCTAssertEqual(web("https://www.dropbox.com/s/abc/a.mp3?dl=0"), "https://www.dropbox.com/s/abc/a.mp3?dl=1")
        XCTAssertEqual(web("https://drive.google.com/file/d/AbC123/view?usp=sharing"),
                       "https://drive.usercontent.google.com/download?export=download&confirm=t&id=AbC123")
        XCTAssertEqual(web("https://github.com/o/r/blob/main/music/a%20b.flac"), "https://raw.githubusercontent.com/o/r/main/music/a%20b.flac")
        XCTAssertEqual(LinkSource.classify("https://archive.org/details/some_item"), .archive(item: "some_item"))
        XCTAssertNotNil(web("https://archive.org/download/some_item/a.mp3"))
        XCTAssertEqual(LinkSource.classify("https://disk.yandex.ru/d/abc"), .yandexDisk(URL(string: "https://disk.yandex.ru/d/abc")!))
        XCTAssertEqual(LinkSource.classify("hello world"), .invalid)
        XCTAssertEqual(LinkSource.classify("ftp://example.com/a.mp3"), .invalid)
    }

    func testArchiveKeepsOneFormatPerRecording() {
        let json = """
        {"files":[{"name":"01 Song.flac","size":"100"},{"name":"01 Song_vbr.mp3","size":"20"},{"name":"01 Song_64kb.mp3"},
        {"name":"02 #Other.ogg"},{"name":"02 #Other.mp3"},{"name":"cover.jpg"},{"name":"locked.mp3","private":"true"}]}
        """
        let files = LinkParser.archiveFiles(metadata: Data(json.utf8), item: "item")
        XCTAssertEqual(files.map(\.name), ["01 Song.flac", "02 #Other.mp3"])
        XCTAssertEqual(files.first?.size, 100)
        XCTAssertEqual(files.last?.url.absoluteString, "https://archive.org/download/item/02%20%23Other.mp3")
    }

    /// Runs only where a real answer was fetched first (see .github/workflows/links.yml).
    func testLiveArchiveAnswer() throws {
        guard let path = ProcessInfo.processInfo.environment["LUME_ARCHIVE_JSON"] else { throw XCTSkip("no live answer") }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let file = try XCTUnwrap(LinkParser.archiveFiles(metadata: data, item: "testmp3testfile").first, "no audio found")
        print("LIVE \(file.url.absoluteString)")
    }

    func testYandexFolder() {
        let json = """
        {"name":"Music","type":"dir","_embedded":{"items":[{"name":"a.mp3","type":"file","file":"https://d.example/1","size":5},
        {"name":"notes.txt","type":"file","file":"https://d.example/2"},{"name":"sub","type":"dir"}]}}
        """
        XCTAssertEqual(LinkParser.yandexFiles(Data(json.utf8)), [RemoteFile(name: "a.mp3", url: URL(string: "https://d.example/1")!, size: 5)])
    }

    func testPageLinksAndPodcastTitles() {
        let base = URL(string: "https://example.com/music/index.html")!
        let page = #"<a href="one.mp3">1</a> <audio src='/two.ogg?x=1&amp;y=2'></audio> <a href="http://cdn.example.com/album.zip">zip</a> <a href="one.mp3">again</a> <img src="c.png">"#
        XCTAssertEqual(LinkParser.files(inPage: page, base: base).map(\.url.absoluteString),
                       ["https://example.com/music/one.mp3", "https://example.com/two.ogg?x=1&y=2", "https://cdn.example.com/album.zip"])
        let feed = #"<rss><channel><title>Show</title><item><title><![CDATA[Ep &amp; 1]]></title><enclosure url="https://p.example/media.mp3" type="audio/mpeg"/></item></channel></rss>"#
        XCTAssertEqual(LinkParser.files(inPage: feed, base: base).map(\.name), ["Ep & 1.mp3"])
    }
}
