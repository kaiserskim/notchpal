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

    /// "R" for red, "w" for white, "?" for anything else, sampled across the middle row.
    private func middleRow(_ image: NSBitmapImageRep) -> String {
        (0..<10).map { step in
            let x = image.pixelsWide * (2 * step + 1) / 20
            guard let color = image.colorAt(x: x, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB) else { return "?" }
            if color.redComponent > 0.9 && color.greenComponent < 0.3 { return "R" }
            return color.greenComponent > 0.9 ? "w" : "?"
        }.joined()
    }

    func testPDFPagesBecomeImages() throws {
        let input = file("two.pdf")
        // The visible part of the page does not start at the origin.
        var box = CGRect(x: 100, y: 50, width: 72, height: 36)
        let context = try XCTUnwrap(CGContext(input as CFURL, mediaBox: &box, nil))
        for _ in 0..<2 {
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 100, y: 50, width: 36, height: 36))
            context.endPDFPage()
        }
        context.closePDF()
        let folder = try PDFConversion.convert(input, to: .png, output: file("two.png"))
        let pages = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(pages, ["two - page 1.png", "two - page 2.png"])
        for page in pages {
            let image = try load(folder.appendingPathComponent(page))
            XCTAssertEqual([image.pixelsWide, image.pixelsHigh], [200, 100])
            XCTAssertEqual(middleRow(image), "RRRRRwwwww")
        }
    }

    /// Scans are images scaled to the page, often with the page rotated.
    func testScannedAndRotatedPage() throws {
        let scan = file("scan.pdf"), rotated = file("rotated.pdf")
        var box = CGRect(x: 0, y: 0, width: 72, height: 36)
        let context = try XCTUnwrap(CGContext(scan as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.draw(makeImage(), in: box)
        context.endPDFPage()
        context.closePDF()
        let image = try load(PDFConversion.convert(scan, to: .png, output: file("scan.png")))
        XCTAssertEqual([image.pixelsWide, image.pixelsHigh], [200, 100])
        XCTAssertEqual(middleRow(image), "RRRRRwwwww")

        let document = try XCTUnwrap(PDFDocument(url: scan))
        document.page(at: 0)?.rotation = 180
        XCTAssertTrue(document.write(to: rotated))
        let half = try load(PDFConversion.convert(rotated, to: .png, output: file("half.png")))
        XCTAssertEqual(middleRow(half), "wwwwwRRRRR")
        document.page(at: 0)?.rotation = 90
        XCTAssertTrue(document.write(to: rotated))
        let quarter = try load(PDFConversion.convert(rotated, to: .png, output: file("quarter.png")))
        XCTAssertEqual([quarter.pixelsWide, quarter.pixelsHigh], [100, 200])
        // Clockwise: the red left half ends up on top.
        let top = try XCTUnwrap(quarter.colorAt(x: 50, y: 40)?.usingColorSpace(.sRGB))
        let bottom = try XCTUnwrap(quarter.colorAt(x: 50, y: 160)?.usingColorSpace(.sRGB))
        XCTAssertLessThan(top.greenComponent, 0.3)
        XCTAssertGreaterThan(bottom.greenComponent, 0.9)
    }

    func testImageBecomesPDFPageOfTheSameSize() throws {
        let png = file("a.png"), pdf = file("a.pdf")
        try ImageConversion.write(makeImage(), to: .png, output: png)
        try ImageConversion.convert(png, to: .pdf, output: pdf)
        let page = try XCTUnwrap(PDFDocument(url: pdf)?.page(at: 0))
        XCTAssertEqual(page.bounds(for: .cropBox), CGRect(x: 0, y: 0, width: 40, height: 20))
        let back = try PDFConversion.convert(pdf, to: .png, output: file("back.png"))
        XCTAssertEqual(middleRow(try load(back)), "RRRRRwwwww")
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
