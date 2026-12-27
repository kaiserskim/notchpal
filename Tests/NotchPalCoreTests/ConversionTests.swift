import XCTest
@testable import NotchPalCore

final class ConversionTests: XCTestCase {
    var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchPal tests \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    func testTargets() {
        XCTAssertTrue(ConversionCatalog.targets(fileExtension: "docx", apps: []).contains(.pdf))
        XCTAssertFalse(ConversionCatalog.targets(fileExtension: "docx", apps: []).contains(.docx))
        XCTAssertFalse(ConversionCatalog.targets(fileExtension: "JPEG", apps: []).contains(.jpg))
        XCTAssertTrue(ConversionCatalog.targets(fileExtension: "webp", apps: []).contains(.png))
        XCTAssertEqual(ConversionCatalog.targets(fileExtension: "pptx", apps: []), [])
        XCTAssertEqual(ConversionCatalog.targets(fileExtension: "pptx", apps: [.keynote]), [.pdf])
        XCTAssertEqual(ConversionCatalog.targets(fileExtension: "zip", apps: [.libreOffice]), [])
    }

    func testCommonTargets() {
        XCTAssertEqual(ConversionCatalog.commonTargets(fileExtensions: ["png", "docx"], apps: []), [.pdf])
        XCTAssertEqual(ConversionCatalog.commonTargets(fileExtensions: ["png", "mp3"], apps: []), [])
        XCTAssertEqual(ConversionCatalog.commonTargets(fileExtensions: [], apps: []), [])
    }

    func testOfficeAppPreference() {
        XCTAssertEqual(ConversionCatalog.officeApps(fileExtension: "docx", apps: Set(OfficeApp.allCases)), [.libreOffice, .pages])
        XCTAssertEqual(ConversionCatalog.officeApps(fileExtension: "key", apps: [.libreOffice]), [])
        XCTAssertEqual(ConversionCatalog.officeApps(fileExtension: "txt", apps: Set(OfficeApp.allCases)), [])
    }

    func testPlacingNeverOverwrites() throws {
        let source = directory.appendingPathComponent("a.txt")
        let target = directory.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try "new".write(to: source, atomically: true, encoding: .utf8)
        try "old".write(to: target.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)

        XCTAssertEqual(try FileNaming.place(source, in: target, move: false).lastPathComponent, "a 2.txt")
        XCTAssertEqual(try FileNaming.place(source, in: target, move: true).lastPathComponent, "a 3.txt")
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("a.txt"), encoding: .utf8), "old")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))

        let inPlace = target.appendingPathComponent("a.txt")
        XCTAssertEqual(try FileNaming.place(inPlace, in: target, move: true), inPlace, "moving to the same folder is a no-op")
    }

    func testRunnerReportsFailureAndTimeout() async throws {
        let ok = try await ToolRunner.run(ToolCommand(executable: "/bin/sh", arguments: ["-c", "echo hi"]))
        XCTAssertEqual(ok, "hi")
        do {
            try await ToolRunner.run(ToolCommand(executable: "/bin/sh", arguments: ["-c", "echo nope >&2; exit 3"]))
            XCTFail("expected an error")
        } catch { XCTAssertEqual(error.localizedDescription, "nope") }
        let started = Date()
        do {
            try await ToolRunner.run(ToolCommand(executable: "/bin/sleep", arguments: ["20"]), timeout: 0.3)
            XCTFail("expected a timeout")
        } catch { XCTAssertLessThan(Date().timeIntervalSince(started), 5) }
    }

    func testToolThatIgnoresTheTimeoutIsKilled() async throws {
        let start = Date()
        do {
            try await ToolRunner.run(ToolCommand(executable: "/bin/sh", arguments: ["-c", "trap '' TERM; while :; do sleep 0.1; done"]), timeout: 0.3)
            XCTFail("should have timed out")
        } catch let error as ToolError { XCTAssertTrue(error.isTimeout) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testToolsGetACleanEnvironment() async throws {
        setenv("PERL5OPT", "-Mevil", 1)
        setenv("DYLD_INSERT_LIBRARIES_TEST", "evil", 1)
        defer { unsetenv("PERL5OPT"); unsetenv("DYLD_INSERT_LIBRARIES_TEST") }
        let output = try await ToolRunner.run(ToolCommand(executable: "/usr/bin/env", arguments: []))
        XCTAssertTrue(output.contains("PATH=/usr/bin:/bin:/usr/sbin:/sbin"), output)
        XCTAssertFalse(output.contains("evil"), output)
    }

    func testSandboxKeepsTheCommandIntact() {
        let inner = ToolCommand(executable: "/usr/bin/textutil", arguments: ["-convert", "a \"b\" (c)"])
        let outer = inner.sandboxed(writingTo: URL(fileURLWithPath: "/no \"such\") folder"))
        XCTAssertEqual(outer.executable, "/usr/bin/sandbox-exec")
        XCTAssertEqual(outer.name, "textutil")
        XCTAssertEqual(Array(outer.arguments.suffix(3)), [inner.executable] + inner.arguments)
        XCTAssertFalse(outer.arguments[1].contains("such"), "paths are passed as parameters, never spliced in")
    }

    func testIWorkScriptKeepsPathsOutOfSource() {
        let input = URL(fileURLWithPath: "/tmp/we\"ird & name.docx")
        let command = ToolCommand.iWork(bundleIdentifier: "com.apple.iWork.Pages", input: input,
                                        output: URL(fileURLWithPath: "/tmp/out.pdf"))
        XCTAssertFalse(command.arguments[1].contains("ird"))
        XCTAssertEqual(command.arguments[2], input.path)
    }

    #if os(macOS)
    func testTextutilRoundTrip() async throws {
        let input = directory.appendingPathComponent("note.md")
        try "Héllo NotchPal".write(to: input, atomically: true, encoding: .utf8)
        let docx = directory.appendingPathComponent("note.docx")
        try await ToolRunner.run(.textutil(input: input, output: docx, to: .docx))
        let text = directory.appendingPathComponent("back.txt")
        try await ToolRunner.run(.textutil(input: docx, output: text, to: .txt))
        XCTAssertTrue(try String(contentsOf: text, encoding: .utf8).contains("Héllo NotchPal"))
    }
    #endif
}
