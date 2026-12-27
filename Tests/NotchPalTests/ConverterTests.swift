import AppKit
import AVFoundation
import ImageIO
import Network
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

    /// The app's own program, which the tests are built next to.
    private func converter() -> Converter {
        Converter(helper: Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("NotchPal"))
    }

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
        let back = file("back.png")
        try PDFConversion.convert(pdf, to: .png, output: back)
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
        let result = try await converter().convert(png, to: .jpg, fallbackDirectory: directory)
        XCTAssertEqual(result.url.lastPathComponent, "photo 2.jpg")
        XCTAssertEqual(try Data(contentsOf: existing), Data("keep me".utf8))
    }

    func testAudioConversion() async throws {
        let source = URL(fileURLWithPath: "/System/Library/Sounds/Ping.aiff")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: source.path))
        let input = file("ping.aiff")
        try FileManager.default.copyItem(at: source, to: input)
        for format in [FileFormat.m4a, .wav, .flac] {
            let result = try await converter().convert(input, to: format, fallbackDirectory: directory)
            XCTAssertEqual(result.url.pathExtension, format.rawValue)
        }
    }

    func testVideoConversion() async throws {
        let movie = file("clip.mov")
        try await makeMovie(movie)
        let result = try await converter().convert(movie, to: .mp4, fallbackDirectory: directory)
        XCTAssertEqual(result.url.lastPathComponent, "clip.mp4")
        let duration = try await AVURLAsset(url: result.url).load(.duration)
        XCTAssertEqual(duration.seconds, 1, accuracy: 0.2)
    }

    private func makeMovie(_ url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<10 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(10)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
            adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 10, timescale: 10))
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }

    // MARK: Merging and reading text

    /// Pages with their number as text, in points.
    private func makePDF(_ name: String, pages: [String], size: CGSize = CGSize(width: 200, height: 100)) throws -> URL {
        let url = file(name)
        var box = CGRect(origin: .zero, size: size)
        let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        for text in pages {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            (text as NSString).draw(at: CGPoint(x: 20, y: 40), withAttributes: [.font: NSFont.systemFont(ofSize: 20)])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    func testMergeKeepsOrderSizeAndRotation() async throws {
        let one = try makePDF("one.pdf", pages: ["alpha", "beta"]), two = try makePDF("two.pdf", pages: ["gamma"], size: CGSize(width: 300, height: 400))
        let turned = try XCTUnwrap(PDFDocument(url: two))
        turned.page(at: 0)?.rotation = 90
        XCTAssertTrue(turned.write(to: two))
        try Data("keep me".utf8).write(to: file("Merged.pdf"))
        let result = try await converter().merge([two, one], fallbackDirectory: directory)
        XCTAssertEqual(result.lastPathComponent, "Merged 2.pdf")
        let merged = try XCTUnwrap(PDFDocument(url: result))
        XCTAssertEqual((0..<merged.pageCount).map { merged.page(at: $0)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) }, ["gamma", "alpha", "beta"])
        XCTAssertEqual(merged.page(at: 0)?.rotation, 90)
        XCTAssertEqual(merged.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: 300, height: 400))
        XCTAssertEqual(PDFDocument(url: one)?.pageCount, 2, "the originals stay as they are")
    }

    func testMergeNamesTheFileThatDoesNotWork() async throws {
        let good = try makePDF("good.pdf", pages: ["x"]), bad = file("bad.pdf"), locked = file("locked.pdf")
        try Data("%PDF-1.4 nonsense".utf8).write(to: bad)
        XCTAssertTrue(PDFDocument(url: good)!.write(to: locked, withOptions: [.userPasswordOption: "a", .ownerPasswordOption: "b"]))
        for file in [bad, locked] {
            do {
                _ = try await converter().merge([good, file], fallbackDirectory: directory)
                XCTFail("\(file.lastPathComponent) should not have been merged")
            } catch { XCTAssertTrue(error.localizedDescription.contains(file.lastPathComponent), error.localizedDescription) }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file("Merged.pdf").path))
    }

    func testTextInAnImage() async throws {
        let picture = file("receipt.png"), empty = file("empty.png")
        let image = NSImage(size: NSSize(width: 900, height: 260), flipped: false) { bounds in
            NSColor.white.set()
            bounds.fill()
            ("Invoice 2041\nTotal due: 319.50" as NSString)
                .draw(in: bounds.insetBy(dx: 40, dy: 40), withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
            return true
        }
        try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation))?.representation(using: .png, properties: [:])).write(to: picture)
        let lines = try await converter().readText(in: picture, keepsLines: true)
        XCTAssertEqual(lines, "Invoice 2041\nTotal due: 319.50")
        let text = try await converter().readText(in: picture, keepsLines: false)
        XCTAssertEqual(text, "Invoice 2041 Total due: 319.50")
        try ImageConversion.write(makeImage(), to: .png, output: empty)
        do {
            _ = try await converter().readText(in: empty, keepsLines: true)
            XCTFail("there is no text in this image")
        } catch { XCTAssertEqual(error.localizedDescription, "No text was found in this image.") }
    }

    func testHelperTakesOnlyWhatItKnows() {
        let job = ConversionHelper(.mergePDFs, inputs: [file("a.pdf"), file("-b.pdf")], output: file("c.pdf"))
        let command = job.command(executable: URL(fileURLWithPath: "/x"))
        let parsed = ConversionHelper(arguments: ["/x"] + command.arguments)
        XCTAssertEqual(parsed?.job, .mergePDFs)
        XCTAssertEqual(parsed?.inputs, job.inputs)
        XCTAssertEqual(parsed?.output, job.output)
        for arguments in [["/x"], ["/x", "--convert-file"], ["/x", "--convert-file", "to-exe", "/a", "/b"], ["/x", "--convert-file", "merge-pdfs", "/a"]] {
            XCTAssertNil(ConversionHelper(arguments: arguments))
        }
    }

    // MARK: Files that mean harm

    func testDamagedFilesAreReportedAndLeaveNothingBehind() async throws {
        for (name, format) in [("a.png", FileFormat.jpg), ("b.pdf", .png), ("c.mov", .mp4), ("d.wav", .m4a), ("e.docx", .pdf)] {
            let input = file(name)
            try Data((0..<5000).map { _ in UInt8.random(in: 0...255) }).write(to: input)
            do {
                let result = try await converter().convert(input, to: format, fallbackDirectory: directory)
                // The text engine takes anything it does not recognize for plain text.
                XCTAssertEqual(name, "e.docx", "\(result.url)")
            } catch {
                XCTAssertFalse(error.localizedDescription.isEmpty)
                XCTAssertLessThan(error.localizedDescription.count, 200, error.localizedDescription)
            }
        }
    }

    /// 100 bytes that claim to be 10 gigapixels.
    func testDecompressionBombIsRefused() async throws {
        let bomb = Self.png(width: 100_000, height: 100_000)
        XCTAssertNil(Artwork.decode(bomb))
        let input = file("bomb.png")
        try bomb.write(to: input)
        do {
            _ = try await converter().convert(input, to: .jpg, fallbackDirectory: directory)
            XCTFail("should have been refused")
        } catch { XCTAssertEqual(error.localizedDescription, "The image is too large to convert on this Mac.") }
    }

    private static func png(width: UInt32, height: UInt32) -> Data {
        func bytes(_ value: UInt32) -> [UInt8] { withUnsafeBytes(of: value.bigEndian, Array.init) }
        func chunk(_ type: String, _ body: [UInt8]) -> [UInt8] {
            let checked = Array(type.utf8) + body
            var crc = UInt32.max
            for byte in checked {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
            }
            return bytes(UInt32(body.count)) + checked + bytes(~crc)
        }
        var file: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        file += chunk("IHDR", bytes(width) + bytes(height) + [8, 6, 0, 0, 0])
        file += chunk("IDAT", [0x78, 0x9C, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01])
        file += chunk("IEND", [])
        return Data(file)
    }

    func testEnormousPDFPageIsScaledDown() throws {
        let pdf = file("huge.pdf"), png = file("huge.png")
        var box = CGRect(x: 0, y: 0, width: 200_000, height: 100_000)
        let context = try XCTUnwrap(CGContext(pdf as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        try PDFConversion.convert(pdf, to: .png, output: png)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(png as CFURL, nil))
        let pixels = try XCTUnwrap(ImageConversion.pixelCount(source))
        XCTAssertLessThan(pixels, 110_000_000)
        XCTAssertGreaterThan(pixels, 1_000_000)
    }

    func testCoversAreShrunkAndOtherFilesRefused() throws {
        let large = file("large.png"), pdf = file("cover.pdf")
        try ImageConversion.write(makeImage(width: 3000, height: 3000), to: .png, output: large)
        XCTAssertEqual(try XCTUnwrap(Artwork.decode(Data(contentsOf: large))).width, 480)
        try ImageConversion.convert(large, to: .pdf, output: pdf)
        XCTAssertNil(try Artwork.decode(Data(contentsOf: pdf)))
        XCTAssertNil(Artwork.decode(Data("<svg/>".utf8)))
    }

    /// A web page must not be able to tell that it was converted.
    func testConvertingAWebPageStaysOffline() async throws {
        let server = try Server()
        for format in [FileFormat.pdf, .docx, .txt] {
            let page = file("page \(format.rawValue).html")
            try "<p>Hello</p><img src=\"http://127.0.0.1:\(server.port)/x.png\">".write(to: page, atomically: true, encoding: .utf8)
            let result = try await converter().convert(page, to: format, fallbackDirectory: directory)
            XCTAssertTrue(FileManager.default.fileExists(atPath: result.url.path))
        }
        XCTAssertEqual(server.connections, 0)
        // For comparison, and to know that the server would have noticed.
        let page = file("page pdf.html")
        try DocumentPrinter.writePDF(of: page, to: file("control.pdf"))
        print("without the sandbox, converting a web page made \(server.connections) connection(s)")
        _ = try? await URLSession.shared.data(from: XCTUnwrap(URL(string: "http://127.0.0.1:\(server.port)/")))
        XCTAssertGreaterThan(server.connections, 0)
    }

    private final class Server: @unchecked Sendable {
        private let listener: NWListener
        private let lock = NSLock()
        private var count = 0
        var connections: Int { lock.withLock { count } }
        let port: UInt16

        init() throws {
            listener = try NWListener(using: .tcp, on: .any)
            let ready = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
            listener.newConnectionHandler = { _ in }
            let queue = DispatchQueue(label: "server")
            listener.start(queue: queue)
            _ = ready.wait(timeout: .now() + 5)
            port = listener.port?.rawValue ?? 0
            listener.newConnectionHandler = { [weak self] connection in
                self?.lock.withLock { self?.count += 1 }
                connection.start(queue: queue)
                connection.send(content: Data("HTTP/1.0 404 Not Found\r\n\r\n".utf8), isComplete: true,
                                completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        deinit { listener.cancel() }
    }

    func testSandboxStopsStrayWritesAndConnections() async throws {
        let server = try Server()
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("notchpal-test-\(UUID().uuidString)")
        for command in [ToolCommand(executable: "/usr/bin/touch", arguments: [home.path]),
                        ToolCommand(executable: "/usr/bin/nc", arguments: ["-z", "-w", "2", "127.0.0.1", "\(server.port)"])] {
            do {
                try await ToolRunner.run(command.sandboxed(writingTo: directory))
                XCTFail("\(command.name) was not stopped")
            } catch {}
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.path))
        XCTAssertEqual(server.connections, 0)
        try await ToolRunner.run(ToolCommand(executable: "/usr/bin/touch", arguments: [file("ok").path]).sandboxed(writingTo: directory))
    }

    func testLibreOffice() async throws {
        XCTAssertFalse(CodeSignature.isLibreOffice(URL(fileURLWithPath: "/System/Applications/TextEdit.app")))
        let converter = converter()
        converter.appURLs = Converter.findApps()
        guard let app = converter.appURLs[.libreOffice] else {
            XCTAssertNil(ProcessInfo.processInfo.environment["EXPECT_LIBREOFFICE"], "LibreOffice was not found")
            throw XCTSkip("LibreOffice is not installed")
        }
        XCTAssertTrue(CodeSignature.isLibreOffice(app))
        let text = file("office.txt"), docx = file("office.docx")
        try "Made by LibreOffice".write(to: text, atomically: true, encoding: .utf8)
        try await ToolRunner.run(.textutil(input: text, output: docx, to: .docx))
        let result = try await converter.convert(docx, to: .pdf, fallbackDirectory: directory)
        XCTAssertNil(result.note, "LibreOffice was used")
        XCTAssertEqual(PDFDocument(url: result.url)?.string?.contains("Made by LibreOffice"), true)
    }
}
