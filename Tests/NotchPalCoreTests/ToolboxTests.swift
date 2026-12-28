import XCTest
@testable import NotchPalCore

final class ClipboardHistoryTests: XCTestCase {
    private func text(_ text: String, at seconds: TimeInterval = 0) -> ClipboardEntry {
        ClipboardEntry(content: .text(text), source: nil, date: Date(timeIntervalSince1970: seconds))
    }

    func testNewestFirstWithoutDuplicates() {
        var history = ClipboardHistory(limit: 3)
        for word in ["a", "b", "c", "a", "d"] { history.add(text(word)) }
        XCTAssertEqual(history.entries.map(\.title), ["d", "a", "c"])
        history.limit = 1
        XCTAssertEqual(history.entries.map(\.title), ["d"])
        history.remove(history.entries[0].id)
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testBlankAndHugeThingsAreLeftOut() {
        var history = ClipboardHistory()
        history.add(text(" \n\t"))
        history.add(text(String(repeating: "x", count: ClipboardHistory.maximumTextLength + 1)))
        history.add(ClipboardEntry(content: .image(Data(count: ClipboardHistory.maximumImageLength + 1), type: "public.png"), source: nil, date: Date()))
        history.add(ClipboardEntry(content: .files([]), source: nil, date: Date()))
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testMemoryIsLimited() {
        var history = ClipboardHistory(limit: 100)
        for byte in 0..<12 {
            history.add(ClipboardEntry(content: .image(Data(repeating: UInt8(byte), count: 15 << 20), type: "public.png"), source: nil, date: Date()))
        }
        XCTAssertLessThanOrEqual(history.entries.reduce(0) { $0 + $1.byteCount }, ClipboardHistory.maximumTotal)
        XCTAssertEqual(history.entries.count, 6)
    }

    func testOldEntriesAreForgotten() {
        var history = ClipboardHistory(lifetime: 60)
        history.add(text("old", at: 0))
        history.add(text("new", at: 50))
        XCTAssertEqual(history.expire(now: Date(timeIntervalSince1970: 59)), Date(timeIntervalSince1970: 60))
        XCTAssertEqual(history.entries.count, 2)
        XCTAssertEqual(history.expire(now: Date(timeIntervalSince1970: 60)), Date(timeIntervalSince1970: 110))
        XCTAssertEqual(history.entries.map(\.title), ["new"])
        history.lifetime = nil
        XCTAssertNil(history.expire(now: Date(timeIntervalSince1970: 1e9)))
        XCTAssertEqual(history.entries.count, 1)
    }

    func testTitleIsOneShortLine() {
        XCTAssertEqual(text("  Hello\n\n  wide   world ").title, "Hello wide world")
        XCTAssertEqual(text(String(repeating: "long ", count: 200_000)).title.count, 200)
        XCTAssertLessThanOrEqual(text("a" + String(repeating: "\u{0301}", count: 100_000)).title.unicodeScalars.count, 200)
    }

    func testPrivateItemsAreSkipped() {
        func allows(_ types: [String], from sources: [String?] = [nil], ignoring apps: [String] = ClipboardPrivacy.defaultIgnoredApps) -> Bool {
            ClipboardPrivacy.allows(types: types, sources: sources, ignoredApps: apps)
        }
        XCTAssertTrue(allows(["public.utf8-plain-text"], from: ["com.apple.Safari"]))
        XCTAssertFalse(allows(["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertFalse(allows(["public.utf8-plain-text", "org.nspasteboard.TransientType"]))
        XCTAssertFalse(allows(["public.utf8-plain-text", "com.apple.is-remote-clipboard"]))
        XCTAssertFalse(allows(["public.utf8-plain-text"], from: ["com.apple.Passwords"]))
        XCTAssertFalse(allows(["public.utf8-plain-text"], from: [nil, "COM.BITWARDEN.DESKTOP"]))
        XCTAssertFalse(allows(["public.utf8-plain-text"], from: ["com.example.bank"], ignoring: ["com.example.bank"]))
    }
}

final class NotesTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testTitle() {
        let now = Date()
        XCTAssertEqual(Note(text: "\n  \n  Groceries \nMilk", modified: now).title, "Groceries")
        XCTAssertEqual(Note(text: "", modified: now).title, "New Note")
        XCTAssertTrue(Note(text: " \n ", modified: now).isEmpty)
        XCTAssertEqual(Note(text: String(repeating: "x", count: 5_000), modified: now).title.count, 100)
    }

    func testSavedForThisUserOnly() throws {
        let file = PrivateFile<[Note]>(folder.appendingPathComponent("notes.json"))
        XCTAssertNil(file.load())
        let notes = [Note(text: "Zwölf Äpfel 🍏", modified: Date(timeIntervalSince1970: 1)), Note(text: "b", modified: Date(timeIntervalSince1970: 2))]
        try file.save([])
        try file.save(notes)
        XCTAssertEqual(file.load(), notes)
        let mode = try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o600)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["notes.json"], "nothing is left behind")
    }

    func testDamagedFileIsKept() throws {
        let file = PrivateFile<[Note]>(folder.appendingPathComponent("notes.json"))
        try Data("{ not json".utf8).write(to: file.url)
        XCTAssertNil(file.load())
        try file.save([Note(text: "new", modified: Date())])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["notes (damaged).json", "notes.json"])
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("notes (damaged).json"), encoding: .utf8), "{ not json")
    }
}

final class WindowArrangementTests: XCTestCase {
    private typealias Window = WindowArrangement.Window
    private let screen = CGRect(x: 0, y: 38, width: 1512, height: 944)

    func testFrameSurvivesAndScales() {
        let frame = CGRect(x: 100, y: 138, width: 756, height: 500)
        let window = Window(app: "a", display: "1", frame: frame, in: screen)
        XCTAssertEqual(window.frame(in: screen), frame)
        let larger = window.frame(in: CGRect(x: -3024, y: 76, width: 3024, height: 1888))
        XCTAssertEqual(larger, CGRect(x: -2824, y: 276, width: 1512, height: 1000))
    }

    func testNonsenseIsDropped() throws {
        func window(_ width: Double, app: String = "a") -> Window {
            var window = Window(app: app, display: "", frame: screen, in: screen)
            window.width = width
            return window
        }
        let checked = WindowArrangement(name: "  A \n B ", windows: [window(0.5), window(.nan), window(1e300), window(0), window(0.5, app: "")]).checked()
        XCTAssertEqual(checked?.windows, [window(0.5)])
        XCTAssertEqual(checked?.name, "A B")
        XCTAssertNil(WindowArrangement(name: "x", windows: [window(-1)]).checked())
        XCTAssertEqual(WindowArrangement(name: "x", windows: Array(repeating: window(0.5), count: 500)).windows.count, WindowArrangement.maximumWindows)
    }

    func testNames() {
        XCTAssertEqual(WindowArrangement.suggestedName(apps: ["Safari", "Safari"]), "Safari")
        XCTAssertEqual(WindowArrangement.suggestedName(apps: ["Safari", "Notes", "Safari"]), "Safari & Notes")
        XCTAssertEqual(WindowArrangement.suggestedName(apps: ["Safari", "Notes", "Mail"]), "Safari + 2")
        XCTAssertNil(WindowArrangement.name("  \n"))
        XCTAssertEqual(WindowArrangement.name(String(repeating: "x", count: 99))?.count, WindowArrangement.maximumNameLength)
    }

    func testWindowsTakeTheClosestPlace() {
        let left = CGRect(x: 0, y: 0, width: 100, height: 100), right = CGRect(x: 500, y: 0, width: 100, height: 100)
        let near = right.offsetBy(dx: 20, dy: 0)
        var pairs = WindowArrangement.match([near, left], to: [left, right])
        XCTAssertEqual(pairs.map(\.window), [1, 0])
        XCTAssertEqual(pairs.map(\.target), [0, 1])
        pairs = WindowArrangement.match([left], to: [right, left])
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(pairs[0].target, 1)
        XCTAssertTrue(WindowArrangement.match([], to: [left]).isEmpty)
    }
}

final class MediaKeyTests: XCTestCase {
    func testKeysAreRecognized() {
        XCTAssertEqual(MediaKeyEvent(data1: 0x00A00)?.key, .volumeUp)
        XCTAssertEqual(MediaKeyEvent(data1: 0x00A00)?.isDown, true)
        XCTAssertEqual(MediaKeyEvent(data1: 0x10B00)?.isDown, false)
        XCTAssertEqual(MediaKeyEvent(data1: 0x30A01)?.isRepeat, true)
        XCTAssertEqual(MediaKeyEvent(data1: 0x70A00)?.isVolume, true)
        XCTAssertEqual(MediaKeyEvent(data1: 0x20A00)?.isVolume, false)
        // Play, eject and nonsense
        for data in [0x100A00, 0xE0A00, -1, .max, .min] { XCTAssertNil(MediaKeyEvent(data1: data)) }
    }

    func testSixteenStepsFromEndToEnd() {
        var value = 0.0
        for _ in 0..<16 { value = Level.step(value, up: true, fine: false) }
        XCTAssertEqual(value, 1)
        XCTAssertEqual(Level.step(value, up: true, fine: false), 1)
        for _ in 0..<64 { value = Level.step(Double(Float(value)), up: false, fine: true) }
        XCTAssertEqual(value, 0)
        XCTAssertEqual(Level.step(0.51, up: true, fine: false), 0.5625, accuracy: 1e-9)
        XCTAssertEqual(Level.step(0.51, up: false, fine: false), 0.5, accuracy: 1e-9)
        XCTAssertEqual(Level.step(.nan, up: false, fine: false), 0)
    }

    func testValuesStayInRange() {
        XCTAssertEqual(Level(kind: .volume, value: 7).percent, 100)
        XCTAssertEqual(Level(kind: .volume, value: .nan).percent, 0)
        XCTAssertEqual(Level(kind: .volume, value: 0.5, isMuted: true).percent, 0)
        XCTAssertEqual(Level(kind: .brightness, value: 0.626).percent, 63)
    }
}
