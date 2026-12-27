import AppKit
import AVFoundation
import ImageIO
import NotchPalCore
import Observation
import PDFKit
import UniformTypeIdentifiers

/// Converts files with what macOS ships, plus LibreOffice or iWork when
/// installed. Originals are never modified and nothing is ever overwritten.
@MainActor
@Observable
final class Converter {
    struct Output {
        let url: URL
        /// Something the user should know about the result.
        var note: String?
    }

    /// Found by `findApps`, which is too slow to call on the main thread.
    var appURLs: [OfficeApp: URL] = [:]
    var installedApps: Set<OfficeApp> { Set(appURLs.keys) }

    /// The program to run as `ConversionHelper`.
    @ObservationIgnored private let helper: URL

    init(helper: URL = Bundle.main.executableURL!) { self.helper = helper }

    nonisolated static func findApps() -> [OfficeApp: URL] {
        var result: [OfficeApp: URL] = [:]
        for app in OfficeApp.allCases {
            result[app] = app.bundleIdentifiers.lazy
                .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
        }
        return result
    }

    private nonisolated static let workPrefix = "NotchPal-"

    /// Clears away what an earlier run could not, because it was cut short.
    nonisolated static func removeLeftovers() {
        DispatchQueue.global(qos: .utility).async {
            let files = FileManager.default
            let names = (try? files.contentsOfDirectory(atPath: files.temporaryDirectory.path)) ?? []
            for name in names where name.hasPrefix(workPrefix) && UUID(uuidString: String(name.dropFirst(workPrefix.count))) != nil {
                try? files.removeItem(at: files.temporaryDirectory.appendingPathComponent(name))
            }
        }
    }

    /// Puts the result into `directory`, or next to the original without one.
    /// If that folder cannot be written to it goes into `fallbackDirectory`.
    func convert(_ input: URL, to format: FileFormat, directory: URL? = nil, fallbackDirectory: URL) async throws -> Output {
        guard let kind = FileKind(fileExtension: input.pathExtension) else {
            throw ToolError("This kind of file cannot be converted.")
        }
        let work = try Self.makeWorkFolder()
        defer { try? FileManager.default.removeItem(at: work) }

        let name = input.deletingPathExtension().lastPathComponent
        var output = work.appendingPathComponent(name).appendingPathExtension(format.rawValue)
        var note: String?

        switch kind {
        case .image:
            try await runHelper(.convert(format), [input], output: output, work: work, timeout: 300)
        case .pdf:
            try await runHelper(.convert(format), [input], output: output, work: work, timeout: 1800)
            let folder = PDFConversion.folder(for: output, format: format)
            if FileManager.default.fileExists(atPath: folder.path) { output = folder }
        case .document where format != .pdf:
            try await run(.textutil(input: input, output: output, to: format), work: work, timeout: 300)
            if format != .txt, Self.isOffice(input) { note = "Converted text and basic styling. Images are not included." }
        case .document, .pagesDocument, .spreadsheet, .presentation:
            note = try await exportPDF(input, kind: kind, output: output, work: work)
        case .audio:
            guard let command = ToolCommand.afconvert(input: input, output: output, to: format) else {
                throw ToolError("This conversion is not supported.")
            }
            try await run(command, work: work, timeout: 1800)
        case .video:
            try await runHelper(.convert(format), [input], output: output, work: work, timeout: 4 * 3600)
        }

        return Output(url: try Self.place(output, in: directory ?? input.deletingLastPathComponent(), or: fallbackDirectory), note: note)
    }

    /// Joins PDFs in the order given.
    func merge(_ inputs: [URL], directory: URL? = nil, fallbackDirectory: URL) async throws -> URL {
        guard let first = inputs.first, inputs.count <= ConversionHelper.maximumInputs else {
            throw ToolError("At most \(ConversionHelper.maximumInputs) PDFs can be merged at a time.")
        }
        let work = try Self.makeWorkFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        let output = work.appendingPathComponent("Merged.pdf")
        try await runHelper(.mergePDFs, inputs, output: output, work: work, timeout: 1800)
        return try Self.place(output, in: directory ?? first.deletingLastPathComponent(), or: fallbackDirectory)
    }

    func readText(in image: URL, keepsLines: Bool) async throws -> String {
        let work = try Self.makeWorkFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        let output = work.appendingPathComponent("text.txt")
        try await runHelper(.readText(keepsLines: keepsLines), [image], output: output, work: work, timeout: 120)
        let reader = try FileHandle(forReadingFrom: output)
        defer { try? reader.close() }
        return String(decoding: try reader.read(upToCount: 1 << 20) ?? Data(), as: UTF8.self)
    }

    private static func makeWorkFolder() throws -> URL {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(workPrefix + UUID().uuidString)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return work
    }

    private static func place(_ output: URL, in directory: URL, or fallback: URL) throws -> URL {
        guard FileManager.default.fileExists(atPath: output.path) else { throw ToolError("The conversion produced no file.") }
        return try (try? FileNaming.place(output, in: directory, move: true)) ?? FileNaming.place(output, in: fallback, move: true)
    }

    /// Conversions give way to whatever else the Mac is doing.
    private func run(_ command: ToolCommand, work: URL, timeout: TimeInterval) async throws {
        try await ToolRunner.run(command.sandboxed(writingTo: work), timeout: timeout, priority: .utility)
    }

    private func runHelper(_ job: ConversionHelper.Job, _ inputs: [URL], output: URL, work: URL, timeout: TimeInterval) async throws {
        let command = ConversionHelper(job, inputs: inputs, output: output).command(executable: helper)
        do {
            try await run(command, work: work, timeout: timeout)
        } catch let error as ToolError where !error.isTimeout {
            throw ToolError(ConversionHelper.message(in: error.message) ?? "The file could not be read. It may be damaged.")
        }
    }

    // MARK: Office documents

    /// Formats whose images and page furniture the system importer leaves out.
    private static func isOffice(_ url: URL) -> Bool {
        ["docx", "doc", "odt"].contains(url.pathExtension.lowercased())
    }

    private func exportPDF(_ input: URL, kind: FileKind, output: URL, work: URL) async throws -> String? {
        var lastError: Error?
        for app in ConversionCatalog.officeApps(fileExtension: input.pathExtension, apps: installedApps) {
            guard let appURL = appURLs[app] else { continue }
            do {
                if app == .libreOffice {
                    guard await Task.detached(operation: { CodeSignature.isLibreOffice(appURL) }).value else {
                        throw ToolError("This copy of LibreOffice has been changed, so NotchPal does not use it.")
                    }
                    try await run(.libreOffice(
                        executable: appURL.appendingPathComponent("Contents/MacOS/soffice").path,
                        input: input, directory: work, profile: work.appendingPathComponent("profile")),
                        work: work, timeout: 300)
                } else if let identifier = Bundle(url: appURL)?.bundleIdentifier {
                    try await ToolRunner.run(.iWork(bundleIdentifier: identifier, input: input, output: output))
                }
                if FileManager.default.fileExists(atPath: output.path) { return nil }
            } catch {
                lastError = error
            }
        }
        guard kind == .document else {
            throw lastError ?? ToolError("Install LibreOffice, or the matching Apple app, to convert this file.")
        }
        try await runHelper(.convert(.pdf), [input], output: output, work: work, timeout: 600)
        return Self.isOffice(input)
            ? "No images or headers. Install Pages or LibreOffice to keep them."
            : nil
    }
}

/// Lays a document out with the system text engine and prints it to a PDF.
@MainActor
enum DocumentPrinter {
    static func writePDF(of input: URL, to output: URL) throws {
        var attributes: NSDictionary?
        var options: [NSAttributedString.DocumentReadingOptionKey: Any] = [:]
        let isPlainText = ["txt", "text", "md", "markdown"].contains(input.pathExtension.lowercased())
        if isPlainText {
            options[.documentType] = NSAttributedString.DocumentType.plain
            options[.characterEncoding] = String.Encoding.utf8.rawValue
        }
        let loaded = try NSAttributedString(url: input, options: options, documentAttributes: &attributes)
        let text = NSMutableAttributedString(attributedString: loaded)
        if isPlainText {
            text.addAttribute(.font, value: NSFont.systemFont(ofSize: 11), range: NSRange(location: 0, length: text.length))
        }

        let info = NSPrintInfo(dictionary: [:])
        func number(_ key: NSAttributedString.DocumentAttributeKey) -> CGFloat? {
            (attributes?[key.rawValue] as? NSNumber).map { CGFloat($0.doubleValue) }
        }
        if let size = (attributes?[NSAttributedString.DocumentAttributeKey.paperSize.rawValue] as? NSValue)?.sizeValue,
           size.width > 100, size.height > 100 {
            info.paperSize = size
        }
        info.leftMargin = number(.leftMargin) ?? 72
        info.rightMargin = number(.rightMargin) ?? 72
        info.topMargin = number(.topMargin) ?? 72
        info.bottomMargin = number(.bottomMargin) ?? 72
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = output

        let width = max(100, info.paperSize.width - info.leftMargin - info.rightMargin)
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        // Otherwise text is drawn white when the system is in dark mode.
        view.appearance = NSAppearance(named: .aqua)
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.textStorage?.setAttributedString(text)
        if let container = view.textContainer { view.layoutManager?.ensureLayout(for: container) }
        view.sizeToFit()

        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        guard operation.run() else { throw ToolError("The document could not be converted to PDF.") }
    }
}

enum ImageConversion {
    static func load(_ input: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw ToolError("The image could not be read.")
        }
        // A small file can unpack to more than fits in memory.
        guard let pixels = pixelCount(source), pixels <= maximumPixels else {
            throw ToolError("The image is too large to convert on this Mac.")
        }
        guard let image = uprightImage(source) else { throw ToolError("The image could not be decoded.") }
        return image
    }

    static func convert(_ input: URL, to format: FileFormat, output: URL) throws {
        let image = try load(input)
        if format == .pdf {
            let size = NSSize(width: image.width, height: image.height)
            guard let page = PDFPage(image: NSImage(cgImage: image, size: size)) else {
                throw ToolError("The image could not be placed in a PDF.")
            }
            let document = PDFDocument()
            document.insert(page, at: 0)
            guard document.write(to: output) else { throw ToolError("The PDF could not be written.") }
        } else {
            try write(image, to: format, output: output)
        }
    }

    /// As many as take up a quarter of this Mac's memory.
    private static let maximumPixels = Int(clamping: ProcessInfo.processInfo.physicalMemory / 16)

    static func pixelCount(_ source: CGImageSource) -> Int? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, width > 0,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, height > 0 else { return nil }
        let (count, overflow) = width.multipliedReportingOverflow(by: height)
        return overflow ? .max : count
    }

    /// Applies the EXIF rotation to the pixels, since not every format can store it.
    private static func uprightImage(_ source: CGImageSource) -> CGImage? {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        guard orientation != 1 else { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        let width = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let height = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func write(_ image: CGImage, to format: FileFormat, output: URL) throws {
        let type: UTType
        switch format {
        case .png: type = .png
        case .jpg: type = .jpeg
        case .heic: type = .heic
        case .tiff: type = .tiff
        case .gif: type = .gif
        default: throw ToolError("This conversion is not supported.")
        }
        let final = format == .jpg ? flattened(image) : image
        guard let destination = CGImageDestinationCreateWithURL(
            output as CFURL, type.identifier as CFString, 1, nil) else {
            throw ToolError("This Mac cannot write \(format.title) files.")
        }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        CGImageDestinationAddImage(destination, final, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ToolError("The image could not be written.") }
    }

    /// JPEG has no transparency. Put the image on white rather than black.
    private static func flattened(_ image: CGImage) -> CGImage {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: break
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(bounds)
        context.draw(image, in: bounds)
        return context.makeImage() ?? image
    }
}

enum PDFConversion {
    /// Where the images go if the PDF has several pages.
    static func folder(for output: URL, format: FileFormat) -> URL {
        let name = output.deletingPathExtension().lastPathComponent
        return output.deletingLastPathComponent().appendingPathComponent("\(name) \(format.rawValue.uppercased())")
    }

    /// Writes and returns `output`, or a folder of images if the PDF has several pages.
    @discardableResult
    static func convert(_ input: URL, to format: FileFormat, output: URL) throws -> URL {
        guard let document = PDFDocument(url: input), !document.isLocked else {
            throw ToolError("The PDF is damaged or protected with a password.")
        }
        if format == .txt {
            guard let text = document.string, !text.isEmpty else {
                throw ToolError("This PDF contains no text (it may be a scan).")
            }
            try text.write(to: output, atomically: true, encoding: .utf8)
            return output
        }
        let name = output.deletingPathExtension().lastPathComponent
        let folder = folder(for: output, format: format)
        let isSinglePage = document.pageCount == 1
        if !isSinglePage { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        for index in 0..<document.pageCount {
            try autoreleasepool {
                guard let page = document.page(at: index), let image = render(page) else {
                    throw ToolError("Page \(index + 1) could not be rendered.")
                }
                let file = isSinglePage ? output
                    : folder.appendingPathComponent("\(name) - page \(index + 1).\(format.rawValue)")
                try ImageConversion.write(image, to: format, output: file)
            }
        }
        return isSinglePage ? output : folder
    }

    /// Pages keep their size, rotation and annotations.
    static func merge(_ inputs: [URL], output: URL) throws {
        let result = PDFDocument()
        // The pages still belong to these.
        var documents: [PDFDocument] = []
        for input in inputs {
            guard let document = PDFDocument(url: input), !document.isLocked, document.pageCount > 0 else {
                throw ToolError("“\(input.lastPathComponent)” is damaged or protected with a password.")
            }
            guard result.pageCount + document.pageCount <= maximumPages else {
                throw ToolError("Together these PDFs have more than \(maximumPages) pages.")
            }
            documents.append(document)
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index) else { throw ToolError("“\(input.lastPathComponent)” is damaged.") }
                result.insert(page, at: result.pageCount)
            }
        }
        guard result.write(to: output) else { throw ToolError("The PDF could not be written.") }
    }

    private static let maximumPages = 20_000

    /// More would be a page of over a meter on each side.
    private static let maximumPixels: CGFloat = 100_000_000

    /// 200 dpi on white, or less for a page that claims to be enormous.
    private static func render(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .cropBox)
        let rotated = page.rotation % 180 != 0
        let area = bounds.width * bounds.height
        guard area.isFinite, area > 0 else { return nil }
        let scale = min(200.0 / 72.0, (maximumPixels / area).squareRoot())
        let width = Int(((rotated ? bounds.height : bounds.width) * scale).rounded())
        let height = Int(((rotated ? bounds.width : bounds.height) * scale).rounded())
        guard width > 0, height > 0, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }
}

enum VideoConversion {
    static func convert(_ input: URL, to format: FileFormat, output: URL) async throws {
        // A movie file can point to parts of itself elsewhere. Do not go there.
        let asset = AVURLAsset(url: input, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
        ])
        let fileType: AVFileType = format == .m4a ? .m4a : format == .mov ? .mov : .mp4
        // Repackaging without re-encoding is instant and lossless when the codecs allow it.
        let presets = format == .m4a
            ? [AVAssetExportPresetAppleM4A]
            : [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality]
        for preset in presets {
            guard let session = AVAssetExportSession(asset: asset, presetName: preset),
                  session.supportedFileTypes.contains(fileType) else { continue }
            session.outputURL = output
            session.outputFileType = fileType
            await session.export()
            if session.status == .completed { return }
            try? FileManager.default.removeItem(at: output)
            if preset == presets.last { throw session.error ?? ToolError("The video could not be converted.") }
        }
        throw ToolError("This video cannot be converted to \(format.title).")
    }
}
