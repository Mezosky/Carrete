import XCTest
@testable import Carrete

final class DownloadTests: XCTestCase {
    private func item(_ url: String) -> LinkItem {
        LinkResolver.makeItem(url: URL(string: url)!, folderID: nil)
    }

    private func playlist(_ text: String) -> DailymotionDownload.Playlist {
        .init(lines: text.split(whereSeparator: \.isNewline),
              base: URL(string: "https://vod3.cf.dmcdn.net/path/video.m3u8")!)
    }

    func testSupportedLinks() {
        XCTAssertTrue(item("https://www.dailymotion.com/video/x123_title").isDownloadable)
        XCTAssertTrue(item("https://dai.ly/x123").isDownloadable)
        XCTAssertTrue(item("https://example.com/file.MP4?query=1").isDownloadable)
        XCTAssertFalse(item("https://example.com/live.m3u8").isDownloadable)
        XCTAssertFalse(item("https://example.com/page").isDownloadable)
        XCTAssertFalse(item("file:///tmp/video.mp4").isDownloadable)
    }

    func testSelectsHighestBandwidthWithCombinedAudio() throws {
        let master = playlist("""
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=800
        low.m3u8
        #EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=700,BANDWIDTH=900
        high.m3u8?token=abc
        #EXT-X-STREAM-INF:BANDWIDTH=1000,AUDIO="separate"
        silent.m3u8
        """)
        XCTAssertEqual(try master.bestVariant()?.absoluteString, "https://vod3.cf.dmcdn.net/path/high.m3u8?token=abc")
    }

    func testInitializationSegmentComesFirst() throws {
        let media = playlist("""
        #EXTM3U
        #EXT-X-MAP:URI="init.mp4"
        #EXTINF:3,
        01.m4s
        #EXTINF:3,
        02.m4s
        #EXT-X-ENDLIST
        """)
        XCTAssertEqual(try media.segments().map(\.lastPathComponent), ["init.mp4", "01.m4s", "02.m4s"])
    }

    func testRejectsLiveProtectedAndExternalSegments() {
        let live = "#EXTM3U\n#EXTINF:3,\npart.ts"
        XCTAssertThrowsError(try playlist(live).segments())
        XCTAssertThrowsError(try playlist(live + "\n#EXT-X-KEY:METHOD=SAMPLE-AES\n#EXT-X-ENDLIST").segments())
        XCTAssertThrowsError(try playlist(live + "\nhttps://evildmcdn.net/x.ts\n#EXT-X-ENDLIST").segments())
    }

    @MainActor
    func testLocalPlaybackPersistsAndFallsBackToOriginal() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = Library(directory: dir)
        var link = item("https://dai.ly/x123")
        let file = dir.appendingPathComponent("prueba.mp4")
        try Data([1]).write(to: file)
        link.localPath = file.path
        library.add(link)
        let saved = try XCTUnwrap(Library(directory: dir).link(id: link.id))
        XCTAssertEqual(saved.playableURL, file)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(saved.playableURL, link.url)
    }
}
