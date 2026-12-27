import CoreGraphics
import XCTest
@testable import Carrete

final class HomeTests: XCTestCase {
    @MainActor
    func testEnglishLibraryLabels() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = Library(directory: directory)
        XCTAssertEqual(library.name(of: .all), "All")
        XCTAssertEqual(library.name(of: .unfiled), "Unfiled")
        XCTAssertEqual(Format.linkCount(0), "No links")
        XCTAssertEqual(Format.linkCount(1), "1 link")
        XCTAssertEqual(Format.linkCount(2), "2 links")
        let folder = library.addFolder(named: "Películas")
        XCTAssertEqual(folder?.name, "Películas")
    }

    func testResumePoint() {
        var item = LinkResolver.makeItem(url: URL(string: "https://example.com/video.mp4")!, folderID: nil)
        item.duration = 240
        item.position = 3
        XCTAssertEqual(item.resumePoint, 0)
        item.position = 80
        XCTAssertEqual(item.resumePoint, 80)
        item.position = 226
        XCTAssertEqual(item.resumePoint, 0)
    }

    @MainActor
    func testFolderAndWatchHistorySurviveRelaunch() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = Library(directory: dir)
        let folder = try XCTUnwrap(library.addFolder(named: "Cine"))
        let id = library.add(url: URL(string: "https://example.com/a.mp4")!, folderID: folder.id)
        library.setPosition(id, 105)
        let saved = Library(directory: dir)
        XCTAssertEqual(saved.links(in: .folder(folder.id)).first?.id, id)
        XCTAssertNotNil(saved.link(id: id)?.lastPlayedAt)
        XCTAssertEqual(saved.link(id: id)?.resumePoint, 105)
        saved.move([id], to: nil)
        XCTAssertEqual(saved.links(in: .unfiled).first?.id, id)
    }

    func testCoverScaling() async throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 180, height: 240, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let store = CoverStore()
        let larger = await store.enhanced(image, width: 360)
        XCTAssertEqual(larger.width, 360)
        XCTAssertEqual(larger.height, 480)
        let unchanged = await store.enhanced(image, width: 150)
        XCTAssertEqual(unchanged.width, 180)
        let capped = await store.enhanced(image, width: 1600)
        XCTAssertEqual(capped.width, 540)
    }
}
