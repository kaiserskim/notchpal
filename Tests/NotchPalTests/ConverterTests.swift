import AppKit
import ImageIO
import NotchPalCore
import PDFKit
import XCTest
@testable import NotchPal

/// Exercises the conversions against the real system frameworks.
@MainActor
final class ConverterTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchPalTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: directory) }

    private func file(_ name: String) -> URL { directory.appendingPathComponent(name) }

    /// Left half opaque red, right half transparent.
    private func makeImage(width: Int = 40, height: Int = 20) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        return context.makeImage()!
    }

    private func load(_ url: URL) throws -> NSBitmapImageRep {
        try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: url)))
    }

    func testTransparentImageBecomesWhiteInJPEG() throws {
        let png = file("a.png"), jpg = file("a.jpg")
        try ImageConversion.write(makeImage(), to: .png, output: png)
        try ImageConversion.convert(png, to: .jpg, output: jpg)
        let color = try XCTUnwrap(load(jpg).colorAt(x: 35, y: 10)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(color.greenComponent, 0.95)
    }

    func testRotationIsApplied() throws {
        let input = file("rotated.jpg"), output = file("rotated.png")
        let destination = CGImageDestinationCreateWithURL(input as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, makeImage(), [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        try ImageConversion.convert(input, to: .png, output: output)
        let result = try load(output)
        XCTAssertEqual([result.pixelsWide, result.pixelsHigh], [20, 40])
    }

    func testPDFPagesBecomeImages() throws {
        let document = PDFDocument()
        for index in 0..<2 {
            let image = NSImage(cgImage: makeImage(), size: NSSize(width: 72, height: 36))
            document.insert(try XCTUnwrap(PDFPage(image: image)), at: index)
        }
        let input = file("two.pdf")
        XCTAssertTrue(document.write(to: input))
        let folder = try PDFConversion.convert(input, to: .png, output: file("two.png"))
        let pages = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(pages, ["two - page 1.png", "two - page 2.png"])
        let color = try XCTUnwrap(load(folder.appendingPathComponent(pages[0])).colorAt(x: 20, y: 20)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(color.redComponent, 0.9)
        XCTAssertLessThan(color.greenComponent, 0.3)
    }

    func testDocxToPDFWithBuiltInEngine() async throws {
        let markdown = file("note.md"), docx = file("note.docx"), pdf = file("note.pdf")
        let body = (1...200).map { "Line \($0) of the NotchPal document." }.joined(separator: "\n")
        try body.write(to: markdown, atomically: true, encoding: .utf8)
        try await ToolRunner.run(.textutil(input: markdown, output: docx, to: .docx))
        try DocumentPrinter.writePDF(of: docx, to: pdf)
        let document = try XCTUnwrap(PDFDocument(url: pdf))
        XCTAssertGreaterThan(document.pageCount, 1)
        let text = try XCTUnwrap(document.string)
        XCTAssertTrue(text.contains("Line 1 of"))
        XCTAssertTrue(text.contains("Line 200 of"))
    }

    func testResultLandsNextToOriginalWithoutOverwriting() async throws {
        let png = file("photo.png"), existing = file("photo.jpg")
        try ImageConversion.write(makeImage(), to: .png, output: png)
        try Data("keep me".utf8).write(to: existing)
        let result = try await Converter().convert(png, to: .jpg, fallbackDirectory: directory)
        XCTAssertEqual(result.url.lastPathComponent, "photo 2.jpg")
        XCTAssertEqual(try Data(contentsOf: existing), Data("keep me".utf8))
    }

    func testAudioConversion() async throws {
        let source = URL(fileURLWithPath: "/System/Library/Sounds/Ping.aiff")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: source.path))
        let input = file("ping.aiff")
        try FileManager.default.copyItem(at: source, to: input)
        for format in [FileFormat.m4a, .wav, .flac] {
            let result = try await Converter().convert(input, to: format, fallbackDirectory: directory)
            XCTAssertEqual(result.url.pathExtension, format.rawValue)
        }
    }
}
