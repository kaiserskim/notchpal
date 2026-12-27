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

    /// A web page decides what it reports as playing.
    func testAbsurdValuesAreHarmless() throws {
        for number in ["1e300", "-1e300", "9.3e18", "1e-300", "0", "-5"] {
            var decoder = NowPlayingDecoder()
            let update = decoder.ingest(line("""
            {"type":"data","diff":false,"payload":{"title":"x","playing":true,"durationMicros":\(number),"elapsedTimeMicros":\(number),"timestampEpochMicros":\(number),"playbackRate":\(number)}}
            """))
            let track = try XCTUnwrap(update?.track)
            XCTAssertLessThanOrEqual(track.duration ?? 0, NowPlayingDecoder.maximumDuration)
            _ = formatPlaybackTime(track.elapsed(at: Date()))
            _ = seekPosition(track.elapsed(at: Date()))
        }
        XCTAssertEqual(formatPlaybackTime(1e300), "--:--")
        XCTAssertEqual(seekPosition(.infinity), 0)
        XCTAssertEqual(seekPosition(1e300), 3_600_000_000_000)
        XCTAssertEqual(seekPosition(1.5), 1_500_000)
    }

    func testLongTextIsCut() throws {
        var decoder = NowPlayingDecoder()
        let accents = "a" + String(repeating: "\u{0301}", count: 100_000)
        let track = try XCTUnwrap(decoder.ingest(line(#"{"type":"data","diff":false,"payload":{"title":"\#(accents)"}}"#))?.track)
        XCTAssertEqual(track.title.unicodeScalars.count, NowPlayingDecoder.maximumTextLength)
    }

    func testEndlessLineIsSkipped() throws {
        var decoder = NowPlayingDecoder()
        let megabyte = Data(repeating: UInt8(ascii: "x"), count: 1 << 20)
        for _ in 0..<40 { XCTAssertNil(decoder.ingest(megabyte)) }
        XCTAssertNil(decoder.ingest(Data("\n".utf8)))
        XCTAssertEqual(decoder.ingest(line(#"{"type":"data","diff":false,"payload":{"title":"Next"}}"#))?.track?.title, "Next")
    }

    /// This took more than 20 seconds when every piece was searched from the start.
    func testLargeCoverArrivesQuickly() throws {
        var decoder = NowPlayingDecoder()
        let cover = Data(repeating: 7, count: 6_000_000)
        let whole = line(#"{"type":"data","diff":false,"payload":{"title":"x","artworkData":"\#(cover.base64EncodedString())"}}"#)
        let start = Date()
        var update: NowPlayingDecoder.Update?
        for offset in stride(from: 0, to: whole.count, by: 16384) {
            update = decoder.ingest(whole[offset..<min(offset + 16384, whole.count)]) ?? update
        }
        XCTAssertEqual(update?.track?.artwork, cover)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testRandomInputNeverCrashes() {
        var random = SystemRandomNumberGenerator()
        let keys = ["title", "artist", "playing", "playbackRate", "durationMicros", "elapsedTimeMicros", "timestampEpochMicros",
                    "artworkData", "bundleIdentifier"]
        let values = ["1e308", "-1e308", "9223372036854775807", "-0", "null", "true", "[]", "{}", #""""#, #""text""#, #""\ud800""#,
                      #""QUJD""#, "1e999", "0.1"]
        for _ in 0..<5_000 {
            var decoder = NowPlayingDecoder()
            for _ in 0..<3 {
                let payload = keys.shuffled().prefix(5).map { "\"\($0)\":\(values.randomElement()!)" }.joined(separator: ",")
                var data = line("{\"type\":\"data\",\"diff\":\(Bool.random()),\"payload\":{\"title\":\"x\",\(payload)}}")
                if Int.random(in: 0..<4) == 0 {
                    data[Int.random(in: 0..<data.count)] = UInt8.random(in: 0...255, using: &random)
                }
                guard let track = decoder.ingest(data)?.track else { continue }
                _ = formatPlaybackTime(track.elapsed(at: Date()))
                _ = track.duration.map(formatPlaybackTime)
                _ = seekPosition(track.elapsed(at: Date()))
            }
        }
    }

    func testTimeFormat() {
        XCTAssertEqual(formatPlaybackTime(65), "1:05")
        XCTAssertEqual(formatPlaybackTime(3725), "1:02:05")
        XCTAssertEqual(formatPlaybackTime(.infinity), "--:--")
    }
}
