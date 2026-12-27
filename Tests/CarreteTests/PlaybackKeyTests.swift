import AppKit
import XCTest
@testable import Carrete

final class PlaybackKeyTests: XCTestCase {
    func testShortcuts() {
        XCTAssertEqual(PlaybackKey("\u{1b}"), .escape)
        XCTAssertEqual(PlaybackKey(" "), .playPause)
        XCTAssertEqual(PlaybackKey("K"), .playPause)
        XCTAssertEqual(PlaybackKey("m"), .mute)
        XCTAssertEqual(PlaybackKey("f"), .fullScreen)
        XCTAssertEqual(PlaybackKey("j"), .seek(-10))
        XCTAssertEqual(PlaybackKey("l"), .seek(10))
        XCTAssertEqual(PlaybackKey("\u{f702}", modifiers: [.function, .numericPad]), .seek(-5))
        XCTAssertEqual(PlaybackKey("\u{f703}"), .seek(5))
        XCTAssertEqual(PlaybackKey("\u{f700}"), .volume(5))
        XCTAssertEqual(PlaybackKey("\u{f701}"), .volume(-5))
    }

    func testKeepsSystemShortcutsAndLimitsRepeats() {
        XCTAssertNil(PlaybackKey("f", modifiers: .command))
        XCTAssertNil(PlaybackKey("\u{f702}", modifiers: .option))
        XCTAssertNil(PlaybackKey("x"))
        XCTAssertFalse(PlaybackKey.escape.repeats)
        XCTAssertFalse(PlaybackKey.playPause.repeats)
        XCTAssertTrue(PlaybackKey.seek(5).repeats)
        XCTAssertTrue(PlaybackKey.volume(-5).repeats)
    }
}
