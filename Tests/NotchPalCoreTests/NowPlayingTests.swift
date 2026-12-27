import XCTest
@testable import NotchPalCore

final class NowPlayingTests: XCTestCase {
    func line(_ json: String) -> Data { Data((json + "\n").utf8) }

    func testFullThenDiff() throws {
        var decoder = NowPlayingDecoder()
        let art = Data([1, 2, 3, 4]).base64EncodedString()
        let first = try XCTUnwrap(decoder.ingest(line("""
        {"type":"data","diff":false,"payload":{"title":"Song","artist":"Band","bundleIdentifier":"com.apple.WebKit.GPU","parentApplicationBundleIdentifier":"com.apple.Safari","playing":true,"playbackRate":1,"durationMicros":200000000,"elapsedTimeMicros":10000000,"timestampEpochMicros":1000000000000,"artworkData":"\(art)"}}
        """)))
        let track = try XCTUnwrap(first.track)
        XCTAssertEqual(track.bundleIdentifier, "com.apple.Safari")
        XCTAssertEqual(track.artwork, Data([1, 2, 3, 4]))
        XCTAssertEqual(track.elapsed(at: Date(timeIntervalSince1970: 1_000_005)), 15, accuracy: 0.001)
        XCTAssertEqual(track.elapsed(at: Date(timeIntervalSince1970: 1_009_999)), 200, "clamped to the duration")

        let paused = try XCTUnwrap(XCTUnwrap(decoder.ingest(line(
            #"{"type":"data","diff":true,"payload":{"playing":false,"artist":null,"elapsedTimeMicros":15000000}}"#))).track)
        XCTAssertEqual(paused.title, "Song")
        XCTAssertNil(paused.artist)
        XCTAssertNotNil(paused.artwork)
        XCTAssertEqual(paused.elapsed(at: Date(timeIntervalSince1970: 1_000_500)), 15)
    }

    func testPlayerQuitting() throws {
        var decoder = NowPlayingDecoder()
        _ = decoder.ingest(line(#"{"type":"data","diff":false,"payload":{"title":"Song","playing":true}}"#))
        XCTAssertEqual(decoder.ingest(line(#"{"type":"data","diff":false,"payload":{}}"#)), .init(track: nil))
    }

    func testChunkedAndMalformedInput() throws {
        var decoder = NowPlayingDecoder()
        let data = line(#"{"type":"data","diff":false,"payload":{"title":"Été 🎵","playing":true}}"#)
        for byte in data.dropLast() { XCTAssertNil(decoder.ingest(Data([byte]))) }
        XCTAssertEqual(decoder.ingest(Data([0x0A]))?.track?.title, "Été 🎵")
        XCTAssertNil(decoder.ingest(line("not json")))
        XCTAssertNil(decoder.ingest(line(#"{"type":"other"}"#)))
    }

    func testTimeFormat() {
        XCTAssertEqual(formatPlaybackTime(65), "1:05")
        XCTAssertEqual(formatPlaybackTime(3725), "1:02:05")
        XCTAssertEqual(formatPlaybackTime(.infinity), "--:--")
    }
}
